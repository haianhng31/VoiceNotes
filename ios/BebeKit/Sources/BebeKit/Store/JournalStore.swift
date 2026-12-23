import Foundation
import GRDB

/// The journal: one SQLite file holding days, activities, the full-text index and the vectors.
final class JournalStore: ObservableObject {
    /// One journal per app, shared by the interface, sync and the host app.
    static let shared = JournalStore()

    let db: DatabaseQueue

    /// What a local edit touched, so sync knows what to upload.
    enum Change {
        case day(String)
        case dayDeleted(String, photos: [String])
        case photosAdded([String])
        case photosRemoved([String])
        case lists
        case voice(String)
        case voiceDeleted(String)
        case everything
    }

    /// Called after local edits. Changes applied from iCloud do not go through here.
    var onChange: ((Change) -> Void)?

    /// Bumped after every write so views re-read what they show.
    @Published private(set) var revision = 0

    init(inMemory: Bool = false) {
        do {
            if inMemory {
                db = try DatabaseQueue()
            } else {
                let folder = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
                )
                db = try DatabaseQueue(path: folder.appendingPathComponent("moody.sqlite").path)
            }
            try Schema.migrator.migrate(db)
            try db.write { db in
                let count = try Int.fetchOne(db, sql: "SELECT count(*) FROM activities") ?? 0
                guard count == 0 else { return }
                for (position, activity) in Schema.defaultActivities.enumerated() {
                    try db.execute(
                        sql: "INSERT INTO activities (name, icon, position) VALUES (?, ?, ?)",
                        arguments: [activity.name, activity.icon, position]
                    )
                }
            }
        } catch {
            fatalError("Could not open the journal: \(error)")
        }
    }

    // MARK: Reading

    func entry(on date: String) -> DayEntry? {
        read { db in try Self.entries(db, "WHERE date = ?", [date]).first } ?? nil
    }

    /// Entries of one month, keyed by day.
    func entries(inMonth start: Date) -> [String: DayEntry] {
        let bounds = DayKey.bounds(ofMonth: start)
        let found = read { db in try Self.entries(db, "WHERE date BETWEEN ? AND ?", [bounds.first, bounds.last]) } ?? []
        return Dictionary(uniqueKeysWithValues: found.map { ($0.date, $0) })
    }

    func recentEntries(limit: Int = 200) -> [DayEntry] {
        read { db in try Self.entries(db, "ORDER BY date DESC LIMIT \(limit)") } ?? []
    }

    func highlightedEntries() -> [DayEntry] {
        read { db in try Self.entries(db, "WHERE highlighted = 1 ORDER BY date DESC") } ?? []
    }

    func dayCount() -> Int {
        read { db in try Int.fetchOne(db, sql: "SELECT count(*) FROM days") ?? 0 } ?? 0
    }

    func activities(includingHidden: Bool = false) -> [Activity] {
        read { db in
            try Row.fetchAll(
                db, sql: "SELECT id, name, icon, hidden FROM activities \(includingHidden ? "" : "WHERE hidden = 0") ORDER BY position"
            ).map { Activity(id: $0["id"], name: $0["name"], icon: $0["icon"], hidden: $0["hidden"]) }
        } ?? []
    }

    static func entries(_ db: Database, _ tail: String, _ arguments: StatementArguments = StatementArguments()) throws -> [DayEntry] {
        let rows = try Row.fetchAll(db, sql: "SELECT date, mood, note, highlighted FROM days \(tail)", arguments: arguments)
        guard !rows.isEmpty else { return [] }
        let dates = rows.map { "'" + ($0["date"] as String) + "'" }.joined(separator: ",")
        let links = try Row.fetchAll(
            db,
            sql: """
                SELECT l.date AS date, a.id AS id, a.name AS name, a.icon AS icon
                FROM day_activities l JOIN activities a ON a.id = l.activity_id
                WHERE l.date IN (\(dates))
                ORDER BY a.position
                """
        )
        var activities: [String: [Activity]] = [:]
        for link in links {
            let date: String = link["date"]
            let activity = Activity(id: link["id"], name: link["name"], icon: link["icon"])
            activities[date, default: []].append(activity)
        }
        var photos: [String: [String]] = [:]
        for photo in try Row.fetchAll(db, sql: "SELECT date, filename FROM photos WHERE date IN (\(dates)) ORDER BY position") {
            photos[photo["date"] as String, default: []].append(photo["filename"] as String)
        }
        var habits: [String: Set<Int64>] = [:]
        for tick in try Row.fetchAll(db, sql: "SELECT date, habit_id FROM day_habits WHERE date IN (\(dates))") {
            habits[tick["date"] as String, default: []].insert(tick["habit_id"] as Int64)
        }
        return rows.map { row in
            let date: String = row["date"]
            return DayEntry(
                date: date,
                mood: Mood(rawValue: row["mood"]) ?? .okay,
                note: row["note"],
                highlighted: row["highlighted"],
                activities: activities[date] ?? [],
                photos: photos[date] ?? [],
                habits: habits[date] ?? []
            )
        }
    }

    // MARK: Writing

    /// Creates or updates a day with the activities the user selected.
    /// `photos` lists the stored photo files in order; nil leaves the day's photos as they are.
    /// `habitIDs` are the habits ticked that day; nil leaves them as they are.
    func save(
        date: String, mood: Mood, note: String, activityIDs: Set<Int64>, highlighted: Bool,
        photos: [String]? = nil, habitIDs: Set<Int64>? = nil
    ) {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = photos == nil ? [] : photoFiles(on: date)
        defer {
            // Files of photos the user removed go once the database no longer points at them.
            let removed = previous.filter { !(photos ?? []).contains($0) }
            removed.forEach(PhotoStore.delete)
            onChange?(.day(date))
            if let photos {
                let added = photos.filter { !previous.contains($0) }
                if !added.isEmpty { onChange?(.photosAdded(added)) }
                if !removed.isEmpty { onChange?(.photosRemoved(removed)) }
            }
        }
        write { db in
            try db.execute(
                sql: """
                    INSERT INTO days (date, mood, note, highlighted, search_text, embedded_model, modified)
                    VALUES (?, ?, ?, ?, '', NULL, ?)
                    ON CONFLICT(date) DO UPDATE SET
                        mood = excluded.mood, note = excluded.note, highlighted = excluded.highlighted,
                        modified = excluded.modified
                    """,
                arguments: [date, mood.rawValue, note, highlighted, Date().timeIntervalSince1970]
            )
            try db.execute(sql: "DELETE FROM day_activities WHERE date = ?", arguments: [date])
            for id in activityIDs {
                try db.execute(
                    sql: "INSERT INTO day_activities (date, activity_id) VALUES (?, ?)", arguments: [date, id]
                )
            }
            if let habitIDs {
                try db.execute(sql: "DELETE FROM day_habits WHERE date = ?", arguments: [date])
                for id in habitIDs {
                    try db.execute(sql: "INSERT INTO day_habits (date, habit_id) VALUES (?, ?)", arguments: [date, id])
                }
            }
            if let photos {
                try db.execute(sql: "DELETE FROM photos WHERE date = ?", arguments: [date])
                for (position, filename) in photos.prefix(PhotoStore.maxPerDay).enumerated() {
                    try db.execute(
                        sql: "INSERT INTO photos (date, position, filename) VALUES (?, ?, ?)", arguments: [date, position, filename]
                    )
                }
            }
            try Self.refreshSearchText(db, date: date)
        }
    }

    func photoFiles(on date: String) -> [String] {
        read { db in
            try String.fetchAll(db, sql: "SELECT filename FROM photos WHERE date = ? ORDER BY position", arguments: [date])
        } ?? []
    }

    func setHighlighted(_ highlighted: Bool, on date: String) {
        write { db in
            try db.execute(
                sql: "UPDATE days SET highlighted = ?, modified = ? WHERE date = ?",
                arguments: [highlighted, Date().timeIntervalSince1970, date]
            )
        }
        onChange?(.day(date))
    }

    func addActivity(name: String, icon: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        write { db in
            let position = (try Int.fetchOne(db, sql: "SELECT max(position) FROM activities") ?? -1) + 1
            try db.execute(
                sql: "INSERT OR IGNORE INTO activities (name, icon, position) VALUES (?, ?, ?)", arguments: [name, icon, position]
            )
        }
        listsChanged()
    }

    /// Hidden activities stay on the days that already have them but are no longer offered.
    func setActivity(_ id: Int64, hidden: Bool) {
        write { db in
            try db.execute(sql: "UPDATE activities SET hidden = ? WHERE id = ?", arguments: [hidden, id])
        }
        listsChanged()
    }

    // MARK: Habits

    func habits(includingArchived: Bool = false) -> [Habit] {
        read { db in
            try Row.fetchAll(
                db, sql: "SELECT id, name, archived FROM habits \(includingArchived ? "" : "WHERE archived = 0") ORDER BY position"
            ).map { Habit(id: $0["id"], name: $0["name"], archived: $0["archived"]) }
        } ?? []
    }

    func addHabit(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        write { db in
            let position = (try Int.fetchOne(db, sql: "SELECT max(position) FROM habits") ?? -1) + 1
            try db.execute(sql: "INSERT OR IGNORE INTO habits (name, position) VALUES (?, ?)", arguments: [name, position])
            // Adding a habit that was archived before brings it back with its history.
            try db.execute(sql: "UPDATE habits SET archived = 0 WHERE name = ?", arguments: [name])
        }
        listsChanged()
    }

    /// Archived habits keep their history but are no longer offered when logging.
    func setHabit(_ id: Int64, archived: Bool) {
        write { db in
            try db.execute(sql: "UPDATE habits SET archived = ? WHERE id = ?", arguments: [archived, id])
        }
        listsChanged()
    }

    /// Ticks or unticks one habit on a day that is already logged.
    func setHabit(_ id: Int64, done: Bool, on date: String) {
        write { db in
            guard try Bool.fetchOne(db, sql: "SELECT 1 FROM days WHERE date = ?", arguments: [date]) == true else { return }
            if done {
                try db.execute(sql: "INSERT OR IGNORE INTO day_habits (date, habit_id) VALUES (?, ?)", arguments: [date, id])
            } else {
                try db.execute(sql: "DELETE FROM day_habits WHERE date = ? AND habit_id = ?", arguments: [date, id])
            }
            try db.execute(sql: "UPDATE days SET modified = ? WHERE date = ?", arguments: [Date().timeIntervalSince1970, date])
            try Self.refreshSearchText(db, date: date)
        }
        onChange?(.day(date))
    }

    /// Every day each habit was ticked.
    func habitDays() -> [Int64: Set<String>] {
        let rows = read { db in try Row.fetchAll(db, sql: "SELECT date, habit_id FROM day_habits") } ?? []
        var days: [Int64: Set<String>] = [:]
        for row in rows {
            days[row["habit_id"] as Int64, default: []].insert(row["date"] as String)
        }
        return days
    }

    /// Current run (ending today, or yesterday while today is still open) and the longest run.
    static func streak(_ days: Set<String>, today: String = DayKey.today) -> HabitStreak {
        guard !days.isEmpty else { return HabitStreak() }
        func previous(_ key: String) -> String {
            DayKey.key(DayKey.calendar.date(byAdding: .day, value: -1, to: DayKey.date(key)) ?? DayKey.date(key))
        }
        var streak = HabitStreak()
        var cursor = days.contains(today) ? today : previous(today)
        while days.contains(cursor) {
            streak.current += 1
            cursor = previous(cursor)
        }
        var run = 0
        var last: String?
        for day in days.sorted() {
            run = (last != nil && previous(day) == last) ? run + 1 : 1
            streak.best = max(streak.best, run)
            last = day
        }
        return streak
    }

    func delete(date: String) {
        let files = photoFiles(on: date)
        defer { files.forEach(PhotoStore.delete) }
        write { db in
            try db.execute(sql: "DELETE FROM days WHERE date = ?", arguments: [date])
        }
        onChange?(.dayDeleted(date, photos: files))
    }

    /// Rebuilds the passage both search indexes read: date in words, mood, activity names, note.
    /// Clearing `embedded_model` hands the day back to the indexer when the text changed.
    static func refreshSearchText(_ db: Database, date: String) throws {
        guard let row = try Row.fetchOne(db, sql: "SELECT mood, note, search_text FROM days WHERE date = ?", arguments: [date]) else {
            return
        }
        let names = try String.fetchAll(
            db,
            sql: """
                SELECT a.name FROM day_activities l JOIN activities a ON a.id = l.activity_id
                WHERE l.date = ? ORDER BY a.position
                """,
            arguments: [date]
        )
        let mood = Mood(rawValue: row["mood"]) ?? .okay
        let note: String = row["note"]
        var parts = [DayKey.spoken(date), mood.phrase]
        if !names.isEmpty {
            parts.append(names.joined(separator: ", "))
        }
        let habits = try String.fetchAll(
            db,
            sql: "SELECT h.name FROM day_habits l JOIN habits h ON h.id = l.habit_id WHERE l.date = ? ORDER BY h.position",
            arguments: [date]
        )
        if !habits.isEmpty {
            parts.append("Habits done: " + habits.joined(separator: ", "))
        }
        if !note.isEmpty {
            parts.append(note)
        }
        let spoken = try Row.fetchAll(
            db, sql: "SELECT title, body FROM voice_notes WHERE date = ? AND state = 0 ORDER BY created", arguments: [date]
        ).map { [$0["title"] as String, $0["body"] as String].filter { !$0.isEmpty }.joined(separator: ". ") }.filter { !$0.isEmpty }
        if !spoken.isEmpty {
            parts.append("Voice notes: " + spoken.joined(separator: ". "))
        }
        let text = parts.joined(separator: ". ")
        if text != (row["search_text"] as String) {
            try db.execute(
                sql: "UPDATE days SET search_text = ?, embedded_model = NULL WHERE date = ?", arguments: [text, date]
            )
        }
    }

    // MARK: Voice notes

    private static let voiceColumns = "id, date, created, title, body, duration, audio, state, status, device"

    static func voice(_ row: Row) -> VoiceNote {
        VoiceNote(
            id: row["id"], date: row["date"], created: Date(timeIntervalSince1970: row["created"]),
            title: row["title"], body: row["body"], duration: row["duration"], audio: row["audio"],
            state: VoiceNote.State(rawValue: row["state"]) ?? .done, status: row["status"], fromDevice: row["device"]
        )
    }

    func voiceNotes(on date: String) -> [VoiceNote] {
        read { db in
            try Row.fetchAll(
                db, sql: "SELECT \(Self.voiceColumns) FROM voice_notes WHERE date = ? ORDER BY created", arguments: [date]
            ).map(Self.voice)
        } ?? []
    }

    /// Newest first.
    func voiceNotes(limit: Int = 500) -> [VoiceNote] {
        read { db in
            try Row.fetchAll(
                db, sql: "SELECT \(Self.voiceColumns) FROM voice_notes ORDER BY created DESC LIMIT \(limit)"
            ).map(Self.voice)
        } ?? []
    }

    func voiceNote(_ id: String) -> VoiceNote? {
        read { db in
            try Row.fetchOne(db, sql: "SELECT \(Self.voiceColumns) FROM voice_notes WHERE id = ?", arguments: [id]).map(Self.voice)
        } ?? nil
    }

    static func upsertVoice(_ db: Database, _ note: VoiceNote, modified: Double, local: Bool?) throws {
        try db.execute(
            sql: """
                INSERT INTO voice_notes (id, date, created, modified, title, body, duration, audio, state, status, device, local)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    date = excluded.date, created = excluded.created, modified = excluded.modified, title = excluded.title,
                    body = excluded.body, duration = excluded.duration, audio = excluded.audio, state = excluded.state,
                    status = excluded.status, device = excluded.device\(local == nil ? "" : ", local = excluded.local")
                """,
            arguments: [
                note.id, note.date, note.created.timeIntervalSince1970, modified, note.title, note.body, note.duration,
                note.audio, note.state.rawValue, note.status, note.fromDevice, local ?? false,
            ]
        )
    }

    /// Makes the journal's copy of this device's voice notes match the app's list.
    /// Notes that arrived from iCloud are left alone: only notes this device made can be removed here.
    func mirrorVoice(_ notes: [VoiceNote]) {
        var changed: [String] = []
        var removed: [String] = []
        do {
            try db.write { db in
                var existing: [String: VoiceNote] = [:]
                var local: Set<String> = []
                for row in try Row.fetchAll(db, sql: "SELECT \(Self.voiceColumns), local FROM voice_notes") {
                    let note = Self.voice(row)
                    existing[note.id] = note
                    if row["local"] as Bool { local.insert(note.id) }
                }
                var dates: Set<String> = []
                let now = Date().timeIntervalSince1970
                for note in notes where existing[note.id] != note || !local.contains(note.id) {
                    try Self.upsertVoice(db, note, modified: now, local: true)
                    changed.append(note.id)
                    dates.insert(note.date)
                    if let before = existing[note.id] { dates.insert(before.date) }
                }
                let kept = Set(notes.map(\.id))
                for id in local where !kept.contains(id) {
                    try db.execute(sql: "DELETE FROM voice_notes WHERE id = ?", arguments: [id])
                    removed.append(id)
                    if let before = existing[id] { dates.insert(before.date) }
                }
                for date in dates {
                    try Self.refreshSearchText(db, date: date)
                }
            }
        } catch {
            print("could not mirror voice notes: \(error)")
        }
        guard !changed.isEmpty || !removed.isEmpty else { return }
        revision += 1
        changed.forEach { onChange?(.voice($0)) }
        removed.forEach { onChange?(.voiceDeleted($0)) }
    }

    // MARK: Sync bookkeeping

    /// The activity and habit lists sync as one record; this stamps when they last changed here.
    private func listsChanged() {
        setSetting("lists_modified", Self.data(Date().timeIntervalSince1970))
        onChange?(.lists)
    }

    static func data(_ value: Double) -> Data { Data(String(value).utf8) }

    static func double(_ data: Data?) -> Double { data.flatMap { Double(String(decoding: $0, as: UTF8.self)) } ?? 0 }

    func setting(_ key: String) -> Data? {
        read { db in try Data.fetchOne(db, sql: "SELECT value FROM settings WHERE key = ?", arguments: [key]) } ?? nil
    }

    /// Does not bump `revision`: settings are not something views show.
    func setSetting(_ key: String, _ value: Data?) {
        do {
            try db.write { db in
                try db.execute(
                    sql: "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                    arguments: [key, value]
                )
            }
        } catch {
            print("could not save setting \(key): \(error)")
        }
    }

    // MARK: Plumbing

    /// Tells views the journal changed after a write made outside `write(_:)`.
    func touch() {
        revision += 1
    }

    func read<T>(_ block: (Database) throws -> T) -> T? {
        do {
            return try db.read(block)
        } catch {
            print("journal read failed: \(error)")
            return nil
        }
    }

    func write(_ block: (Database) throws -> Void) {
        do {
            try db.write(block)
            revision += 1
        } catch {
            print("journal write failed: \(error)")
        }
    }
}
