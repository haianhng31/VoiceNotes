import CloudKit
import Foundation
import GRDB

/// Keeps the journal in the user's private iCloud database and in step across their devices.
///
/// Modelled on River: a `CKSyncEngine` over one custom zone, with every local edit queued for upload
/// straight away and silent pushes bringing other devices' edits in. Records:
/// - `Day`, named `day-<yyyy-MM-dd>`: mood, note, highlight, and the names of its activities, habits and photos.
/// - `Photo`, named `photo-<file name>`: the image file as an asset.
/// - `Lists`, named `lists`: the activity and habit lists as one JSON payload.
/// When two devices edit the same day, the more recently edited copy wins.
@MainActor
final class CloudSync: ObservableObject, CKSyncEngineDelegate {
    enum Status: Equatable {
        case starting
        case off(String)
        case syncing
        case synced(Date)
        case failed(String)

        var label: String {
            switch self {
            case .starting: "Starting"
            case .off(let reason): reason
            case .syncing: "Syncing"
            case .synced(let date): "Synced " + date.formatted(date: .omitted, time: .shortened)
            case .failed(let reason): reason
            }
        }

        var isHealthy: Bool {
            switch self {
            case .starting, .syncing, .synced: true
            case .off, .failed: false
            }
        }
    }

    static let containerID = "iCloud.app.moody.journal"
    static let zone = CKRecordZone.ID(zoneName: "Journal", ownerName: CKCurrentUserDefaultName)
    private static let stateKey = "sync_state"

    @Published private(set) var status = Status.starting
    /// Technical detail behind a problem, shown in Settings.
    @Published private(set) var detail = ""

    private let store: JournalStore
    private var engine: CKSyncEngine?
    private var sendTask: Task<Void, Never>?

    init(store: JournalStore) {
        self.store = store
    }

    // MARK: Lifecycle

    func start() {
        guard engine == nil else { return }
        let saved = store.setting(Self.stateKey).flatMap {
            try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
        let database = CKContainer(identifier: Self.containerID).privateCloudDatabase
        let configuration = CKSyncEngine.Configuration(database: database, stateSerialization: saved, delegate: self)
        engine = CKSyncEngine(configuration)
        if saved == nil {
            queueEverything()
        }
        store.onChange = { [weak self] change in
            Task { @MainActor in self?.local(change) }
        }
        Task { await refresh() }
    }

    /// Pulls what other devices changed, then pushes what changed here.
    func refresh() async {
        guard let engine else { return }
        do {
            let account = try await CKContainer(identifier: Self.containerID).accountStatus()
            guard account == .available else {
                switch account {
                case .noAccount: status = .off("Sign in to iCloud to sync")
                case .restricted: status = .off("iCloud is restricted on this device")
                case .temporarilyUnavailable: status = .off("iCloud is temporarily unavailable")
                default: status = .off("Could not check the iCloud account")
                }
                detail = "Account status \(account.rawValue)"
                return
            }
            detail = ""
            status = .syncing
            try await engine.fetchChanges()
            try await engine.sendChanges()
            status = .synced(Date())
        } catch {
            status = .failed(self.describe(error))
        }
    }

    // MARK: Local edits

    private func local(_ change: JournalStore.Change) {
        guard let engine else { return }
        switch change {
        case .day(let date):
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(Self.id("day-" + date))])
        case .dayDeleted(let date, let photos):
            engine.state.add(
                pendingRecordZoneChanges: [.deleteRecord(Self.id("day-" + date))] + photos.map { .deleteRecord(Self.id("photo-" + $0)) }
            )
        case .photosAdded(let files):
            engine.state.add(pendingRecordZoneChanges: files.map { .saveRecord(Self.id("photo-" + $0)) })
        case .photosRemoved(let files):
            engine.state.add(pendingRecordZoneChanges: files.map { .deleteRecord(Self.id("photo-" + $0)) })
        case .lists:
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(Self.id("lists"))])
        case .voice(let id):
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(Self.id("voice-" + id))])
        case .voiceDeleted(let id):
            engine.state.add(pendingRecordZoneChanges: [.deleteRecord(Self.id("voice-" + id))])
        case .everything:
            queueEverything()
        }
        scheduleSend()
    }

    private func queueEverything() {
        guard let engine else { return }
        let found = store.read { db -> ([String], [String], [String]) in
            (
                try String.fetchAll(db, sql: "SELECT date FROM days"),
                try String.fetchAll(db, sql: "SELECT filename FROM photos"),
                try String.fetchAll(db, sql: "SELECT id FROM voice_notes WHERE local = 1 AND state != 1")
            )
        }
        let (dates, files, voices) = found ?? ([], [], [])
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
        engine.state.add(
            pendingRecordZoneChanges: [.saveRecord(Self.id("lists"))]
                + dates.map { .saveRecord(Self.id("day-" + $0)) }
                + files.map { .saveRecord(Self.id("photo-" + $0)) }
                + voices.map { .saveRecord(Self.id("voice-" + $0)) }
        )
    }

    /// Sends about a second after the last edit, so a burst of edits goes up together.
    /// Detached on purpose: CloudKit refuses a send that is started from inside one of its own callbacks,
    /// and an ordinary Task created there would still count as inside it.
    private func scheduleSend() {
        sendTask?.cancel()
        sendTask = Task.detached { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.sendNow()
        }
    }

    private func sendNow() async {
        guard let engine else { return }
        if case .off = status {
            await refresh()
            return
        }
        status = .syncing
        do {
            try await engine.sendChanges()
            status = .synced(Date())
        } catch {
            status = .failed(describe(error))
        }
    }

    // MARK: CKSyncEngineDelegate

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { recordID in
            if let record = await self.record(for: recordID) {
                return record
            }
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return nil
        }
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            store.setSetting(Self.stateKey, try? JSONEncoder().encode(update.stateSerialization))
        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                queueEverything()
                scheduleSend()
            case .signOut:
                forgetCloud()
                status = .off("Sign in to iCloud to sync")
            case .switchAccounts:
                forgetCloud()
                queueEverything()
                scheduleSend()
            @unknown default:
                break
            }
        case .fetchedDatabaseChanges(let fetched):
            if fetched.deletions.contains(where: { $0.zoneID == Self.zone }) {
                // The zone was removed from iCloud: this device's copy becomes the one to upload again.
                forgetCloud()
                queueEverything()
                scheduleSend()
            }
        case .fetchedRecordZoneChanges(let fetched):
            print("iCloud: received \(fetched.modifications.map(\.record.recordID.recordName)), removed \(fetched.deletions.map(\.recordID.recordName))")
            received(
                modified: fetched.modifications.map(\.record),
                deleted: fetched.deletions.map { ($0.recordID, $0.recordType) }
            )
        case .sentRecordZoneChanges(let sent):
            print("iCloud: sent \(sent.savedRecords.map(\.recordID.recordName)), failed \(sent.failedRecordSaves.map(\.record.recordID.recordName))")
            self.sent(sent)
        case .didFetchChanges, .didSendChanges:
            if status.isHealthy { status = .synced(Date()) }
        default:
            break
        }
    }

    // MARK: Building records

    private static func id(_ name: String) -> CKRecord.ID {
        CKRecord.ID(recordName: name, zoneID: zone)
    }

    /// A record carrying the server's bookkeeping from the last time it was seen, or a new one.
    private func base(_ name: String, type: String) -> CKRecord {
        let stored = store.read { db in
            try Data.fetchOne(db, sql: "SELECT system FROM cloud_records WHERE name = ?", arguments: [name])
        } ?? nil
        if let stored, let coder = try? NSKeyedUnarchiver(forReadingFrom: stored) {
            coder.requiresSecureCoding = true
            if let record = CKRecord(coder: coder) {
                return record
            }
        }
        return CKRecord(recordType: type, recordID: Self.id(name))
    }

    private func remember(_ record: CKRecord) {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        let data = coder.encodedData
        try? store.db.write { db in
            try db.execute(
                sql: "INSERT INTO cloud_records (name, system) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET system = excluded.system",
                arguments: [record.recordID.recordName, data]
            )
        }
    }

    private func forget(_ name: String) {
        try? store.db.write { db in try db.execute(sql: "DELETE FROM cloud_records WHERE name = ?", arguments: [name]) }
    }

    private func forgetCloud() {
        try? store.db.write { db in try db.execute(sql: "DELETE FROM cloud_records") }
    }

    private func record(for id: CKRecord.ID) -> CKRecord? {
        let name = id.recordName
        if name == "lists" {
            guard let payload = listsPayload() else { return nil }
            let record = base(name, type: "Lists")
            record["payload"] = payload as NSData
            record["modified"] = JournalStore.double(store.setting("lists_modified")) as NSNumber
            return record
        }
        if name.hasPrefix("day-") {
            let date = String(name.dropFirst(4))
            let found = store.read { db -> (Row, [String], [String], [String])? in
                guard let row = try Row.fetchOne(
                    db, sql: "SELECT mood, note, highlighted, modified FROM days WHERE date = ?", arguments: [date]
                ) else { return nil }
                let activities = try String.fetchAll(
                    db,
                    sql: "SELECT a.name FROM day_activities l JOIN activities a ON a.id = l.activity_id WHERE l.date = ? ORDER BY a.position",
                    arguments: [date]
                )
                let habits = try String.fetchAll(
                    db,
                    sql: "SELECT h.name FROM day_habits l JOIN habits h ON h.id = l.habit_id WHERE l.date = ? ORDER BY h.position",
                    arguments: [date]
                )
                let photos = try String.fetchAll(
                    db, sql: "SELECT filename FROM photos WHERE date = ? ORDER BY position", arguments: [date]
                )
                return (row, activities, habits, photos)
            }
            guard let (row, activities, habits, photos) = found ?? nil else { return nil }
            let record = base(name, type: "Day")
            record["mood"] = (row["mood"] as Int) as NSNumber
            record["note"] = (row["note"] as String) as NSString
            record["highlighted"] = ((row["highlighted"] as Bool) ? 1 : 0) as NSNumber
            record["modified"] = (row["modified"] as Double) as NSNumber
            record["activities"] = activities.isEmpty ? nil : activities as NSArray
            record["habits"] = habits.isEmpty ? nil : habits as NSArray
            record["photos"] = photos.isEmpty ? nil : photos as NSArray
            return record
        }
        if name.hasPrefix("voice-") {
            let id = String(name.dropFirst(6))
            let found = store.read { db -> (VoiceNote, Double)? in
                guard let row = try Row.fetchOne(
                    db,
                    sql: "SELECT id, date, created, title, body, duration, audio, state, status, device, modified FROM voice_notes WHERE id = ?",
                    arguments: [id]
                ) else { return nil }
                return (JournalStore.voice(row), row["modified"] as Double)
            }
            // A note still being recorded is not uploaded; it is queued again when it finishes.
            guard let (note, modified) = found ?? nil, note.state != .recording else { return nil }
            let record = base(name, type: "Voice")
            record["date"] = note.date as NSString
            record["created"] = note.created.timeIntervalSince1970 as NSNumber
            record["modified"] = modified as NSNumber
            record["title"] = note.title as NSString
            record["body"] = note.body as NSString
            record["duration"] = note.duration.map { $0 as NSNumber }
            record["state"] = note.state.rawValue as NSNumber
            record["status"] = note.status as NSString
            record["device"] = (note.fromDevice ? 1 : 0) as NSNumber
            record["audioName"] = note.audio.map { $0 as NSString }
            if let audio = note.audio, VoiceAudio.exists(audio) {
                record["audio"] = CKAsset(fileURL: VoiceAudio.url(audio))
            }
            return record
        }
        if name.hasPrefix("photo-") {
            let filename = String(name.dropFirst(6))
            let url = PhotoStore.url(filename)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            let record = base(name, type: "Photo")
            record["filename"] = filename as NSString
            record["asset"] = CKAsset(fileURL: url)
            return record
        }
        return nil
    }

    private struct Lists: Codable {
        struct ActivityItem: Codable {
            var name: String
            var icon: String
            var position: Int
            var hidden: Bool
        }

        struct HabitItem: Codable {
            var name: String
            var position: Int
            var archived: Bool
        }

        var activities: [ActivityItem]
        var habits: [HabitItem]
    }

    private func listsPayload() -> Data? {
        let lists = store.read { db in
            Lists(
                activities: try Row.fetchAll(db, sql: "SELECT name, icon, position, hidden FROM activities ORDER BY position").map {
                    Lists.ActivityItem(name: $0["name"], icon: $0["icon"], position: $0["position"], hidden: $0["hidden"])
                },
                habits: try Row.fetchAll(db, sql: "SELECT name, position, archived FROM habits ORDER BY position").map {
                    Lists.HabitItem(name: $0["name"], position: $0["position"], archived: $0["archived"])
                }
            )
        }
        return lists.flatMap { try? JSONEncoder().encode($0) }
    }

    // MARK: Applying what iCloud sent

    private func received(modified: [CKRecord], deleted: [(CKRecord.ID, CKRecord.RecordType)]) {
        guard let engine else { return }
        var resend: [CKRecord.ID] = []
        // Lists first, so days can attach to activities and habits that arrive in the same batch.
        for record in modified.sorted(by: { Self.order($0) < Self.order($1) }) where record.recordID.zoneID == Self.zone {
            remember(record)
            switch record.recordType {
            case "Lists":
                if applyLists(record) { resend.append(record.recordID) }
            case "Day":
                if applyDay(record) { resend.append(record.recordID) }
            case "Photo":
                applyPhoto(record)
            case "Voice":
                if applyVoice(record) { resend.append(record.recordID) }
            default:
                break
            }
        }
        for (recordID, type) in deleted where recordID.zoneID == Self.zone {
            let name = recordID.recordName
            forget(name)
            if type == "Day", name.hasPrefix("day-") {
                let date = String(name.dropFirst(4))
                let files = store.photoFiles(on: date)
                try? store.db.write { db in try db.execute(sql: "DELETE FROM days WHERE date = ?", arguments: [date]) }
                files.forEach(PhotoStore.delete)
            } else if type == "Voice", name.hasPrefix("voice-") {
                let id = String(name.dropFirst(6))
                let audio = store.voiceNote(id)?.audio
                try? store.db.write { db in
                    // Only a copy that came from iCloud is removed; a note this device made stays its own.
                    try db.execute(sql: "DELETE FROM voice_notes WHERE id = ? AND local = 0", arguments: [id])
                }
                if store.voiceNote(id) == nil, let audio, VoiceAudio.exists(audio) {
                    try? FileManager.default.removeItem(at: VoiceAudio.url(audio))
                }
            } else if type == "Photo", name.hasPrefix("photo-") {
                let filename = String(name.dropFirst(6))
                let used = store.read { db in
                    try Bool.fetchOne(db, sql: "SELECT 1 FROM photos WHERE filename = ?", arguments: [filename])
                } ?? nil
                if used != true {
                    PhotoStore.delete(filename)
                }
            }
        }
        if !resend.isEmpty {
            engine.state.add(pendingRecordZoneChanges: resend.map { .saveRecord($0) })
            scheduleSend()
        }
        store.touch()
    }

    private static func order(_ record: CKRecord) -> Int {
        switch record.recordType {
        case "Lists": 0
        case "Day": 1
        default: 2
        }
    }

    /// Returns true when this device's copy is newer and should be uploaded over the one received.
    private func applyLists(_ record: CKRecord) -> Bool {
        guard let payload = record["payload"] as? Data, let lists = try? JSONDecoder().decode(Lists.self, from: payload) else {
            return false
        }
        let remote = (record["modified"] as? Double) ?? 0
        let local = JournalStore.double(store.setting("lists_modified"))
        try? store.db.write { db in
            for item in lists.activities {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO activities (name, icon, position, hidden) VALUES (?, ?, ?, ?)",
                    arguments: [item.name, item.icon, item.position, item.hidden]
                )
                if remote > local {
                    try db.execute(
                        sql: "UPDATE activities SET icon = ?, position = ?, hidden = ? WHERE name = ?",
                        arguments: [item.icon, item.position, item.hidden, item.name]
                    )
                }
            }
            for item in lists.habits {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO habits (name, position, archived) VALUES (?, ?, ?)",
                    arguments: [item.name, item.position, item.archived]
                )
                if remote > local {
                    try db.execute(
                        sql: "UPDATE habits SET position = ?, archived = ? WHERE name = ?",
                        arguments: [item.position, item.archived, item.name]
                    )
                }
            }
        }
        if remote > local {
            store.setSetting("lists_modified", JournalStore.data(remote))
        }
        return local > remote
    }

    /// Returns true when this device's copy of the day is newer and should be uploaded.
    private func applyDay(_ record: CKRecord) -> Bool {
        let name = record.recordID.recordName
        guard name.hasPrefix("day-"), let mood = record["mood"] as? Int else { return false }
        let date = String(name.dropFirst(4))
        let remote = (record["modified"] as? Double) ?? 0
        let note = (record["note"] as? String) ?? ""
        let highlighted = ((record["highlighted"] as? Int) ?? 0) != 0
        let activities = (record["activities"] as? [String]) ?? []
        let habits = (record["habits"] as? [String]) ?? []
        let photos = (record["photos"] as? [String]) ?? []
        var localIsNewer = false
        var obsolete: [String] = []
        do {
            try store.db.write { db in
                let local = try Double.fetchOne(db, sql: "SELECT modified FROM days WHERE date = ?", arguments: [date])
                if let local, local >= remote {
                    localIsNewer = local > remote
                    return
                }
                obsolete = try String.fetchAll(db, sql: "SELECT filename FROM photos WHERE date = ?", arguments: [date])
                    .filter { !photos.contains($0) }
                try db.execute(
                    sql: """
                        INSERT INTO days (date, mood, note, highlighted, search_text, embedded_model, modified)
                        VALUES (?, ?, ?, ?, '', NULL, ?)
                        ON CONFLICT(date) DO UPDATE SET
                            mood = excluded.mood, note = excluded.note, highlighted = excluded.highlighted,
                            modified = excluded.modified
                        """,
                    arguments: [date, min(max(mood, 1), 5), note, highlighted, remote]
                )
                try db.execute(sql: "DELETE FROM day_activities WHERE date = ?", arguments: [date])
                for activity in activities {
                    let position = (try Int.fetchOne(db, sql: "SELECT max(position) FROM activities") ?? -1) + 1
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO activities (name, icon, position) VALUES (?, 'star', ?)", arguments: [activity, position]
                    )
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO day_activities (date, activity_id) SELECT ?, id FROM activities WHERE name = ?",
                        arguments: [date, activity]
                    )
                }
                try db.execute(sql: "DELETE FROM day_habits WHERE date = ?", arguments: [date])
                for habit in habits {
                    let position = (try Int.fetchOne(db, sql: "SELECT max(position) FROM habits") ?? -1) + 1
                    try db.execute(sql: "INSERT OR IGNORE INTO habits (name, position) VALUES (?, ?)", arguments: [habit, position])
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO day_habits (date, habit_id) SELECT ?, id FROM habits WHERE name = ?",
                        arguments: [date, habit]
                    )
                }
                try db.execute(sql: "DELETE FROM photos WHERE date = ?", arguments: [date])
                for (position, filename) in photos.prefix(PhotoStore.maxPerDay).enumerated() where !filename.contains("/") {
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO photos (date, position, filename) VALUES (?, ?, ?)",
                        arguments: [date, position, filename]
                    )
                }
                try JournalStore.refreshSearchText(db, date: date)
            }
        } catch {
            print("could not apply \(name) from iCloud: \(error)")
        }
        obsolete.forEach(PhotoStore.delete)
        return localIsNewer
    }

    /// Returns true when this device's copy of the voice note is newer and should be uploaded.
    private func applyVoice(_ record: CKRecord) -> Bool {
        let name = record.recordID.recordName
        guard name.hasPrefix("voice-"), let date = record["date"] as? String else { return false }
        let id = String(name.dropFirst(6))
        let remote = (record["modified"] as? Double) ?? 0
        let audio = (record["audioName"] as? String).flatMap { $0.contains("/") ? nil : $0 }
        let note = VoiceNote(
            id: id, date: date, created: Date(timeIntervalSince1970: (record["created"] as? Double) ?? remote),
            title: (record["title"] as? String) ?? "", body: (record["body"] as? String) ?? "",
            duration: record["duration"] as? Double, audio: audio,
            state: VoiceNote.State(rawValue: (record["state"] as? Int) ?? 0) ?? .done,
            status: (record["status"] as? String) ?? "", fromDevice: ((record["device"] as? Int) ?? 0) != 0
        )
        var localIsNewer = false
        try? store.db.write { db in
            let local = try Double.fetchOne(db, sql: "SELECT modified FROM voice_notes WHERE id = ?", arguments: [id])
            if let local, local >= remote {
                localIsNewer = local > remote
                return
            }
            try JournalStore.upsertVoice(db, note, modified: remote, local: nil)
            try JournalStore.refreshSearchText(db, date: date)
        }
        if let audio, !VoiceAudio.exists(audio), let asset = record["audio"] as? CKAsset, let source = asset.fileURL {
            try? FileManager.default.copyItem(at: source, to: VoiceAudio.url(audio))
        }
        return localIsNewer
    }

    private func applyPhoto(_ record: CKRecord) {
        let name = record.recordID.recordName
        guard name.hasPrefix("photo-"), let asset = record["asset"] as? CKAsset, let source = asset.fileURL else { return }
        let filename = String(name.dropFirst(6))
        guard !filename.contains("/") else { return }
        let destination = PhotoStore.url(filename)
        guard !FileManager.default.fileExists(atPath: destination.path) else { return }
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            print("could not store photo \(filename) from iCloud: \(error)")
        }
    }

    // MARK: After an upload

    private func sent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) {
        guard let engine else { return }
        for record in sent.savedRecords {
            remember(record)
        }
        for recordID in sent.deletedRecordIDs {
            forget(recordID.recordName)
        }
        var retry: [CKRecord.ID] = []
        var conflicts: [CKRecord] = []
        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Another device saved this record first: take its copy, then let the newer edit win.
                if let server = failure.error.serverRecord {
                    conflicts.append(server)
                }
            case .zoneNotFound, .userDeletedZone:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
                retry.append(recordID)
            case .unknownItem:
                forget(recordID.recordName)
                retry.append(recordID)
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited,
                 .notAuthenticated, .operationCancelled:
                break
            default:
                status = .failed(self.describe(failure.error))
                print("could not upload \(recordID.recordName): \(failure.error)")
            }
        }
        if !conflicts.isEmpty {
            received(modified: conflicts, deleted: [])
        }
        if !retry.isEmpty {
            engine.state.add(pendingRecordZoneChanges: retry.map { .saveRecord($0) })
            scheduleSend()
        }
    }

    private func describe(_ error: Error) -> String {
        detail = String(describing: error)
        return Self.summary(error)
    }

    private static func summary(_ error: Error) -> String {
        guard let error = error as? CKError else { return "Sync failed: \(error.localizedDescription)" }
        switch error.code {
        case .notAuthenticated: return "iCloud did not accept this app (not authenticated)"
        case .networkFailure, .networkUnavailable: return "Offline. Changes will sync later"
        case .quotaExceeded: return "iCloud storage is full"
        default: return "Sync failed: \(error.localizedDescription)"
        }
    }
}
