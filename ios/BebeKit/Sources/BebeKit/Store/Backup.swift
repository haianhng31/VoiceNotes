import Foundation
import GRDB
import SwiftUI
import UniformTypeIdentifiers

/// Export and import of the whole journal as one file the user keeps wherever they like.
///
/// The file is a small archive: a magic line, then entries of
/// `[UInt32 name length][name][UInt64 data length][data]`, all big-endian.
/// The first entry is `journal.json`; every photo follows as `photos/<file name>`.
enum Backup {
    static let fileExtension = "moodybackup"
    private static let magic = Data("MOODYBK1\n".utf8)

    struct Journal: Codable {
        var version = 1
        var exportedAt: Date
        var activities: [ActivityRecord]
        var days: [DayRecord]
        /// Absent in backups made before habits existed.
        var habits: [HabitRecord]?
    }

    struct HabitRecord: Codable {
        var name: String
        var position: Int
        var archived: Bool
    }

    struct ActivityRecord: Codable {
        var name: String
        var icon: String
        var position: Int
        var hidden: Bool
    }

    struct DayRecord: Codable {
        var date: String
        var mood: Int
        var note: String
        var highlighted: Bool
        var modified: Double
        var activities: [String]
        var photos: [String]
        var habits: [String]?
    }

    struct Summary: Equatable {
        var added = 0
        var updated = 0
        var unchanged = 0
        var photos = 0

        var message: String {
            "Added \(added) days, updated \(updated), left \(unchanged) as they were. \(photos) photos restored."
        }
    }

    enum Failure: LocalizedError {
        case notABackup
        case damaged

        var errorDescription: String? {
            switch self {
            case .notABackup: "This file is not a bebe backup."
            case .damaged: "The backup file is incomplete or damaged."
            }
        }
    }

    static func defaultName(_ date: Date = Date()) -> String {
        "bebe Backup \(DayKey.key(date))"
    }

    // MARK: Export

    /// Writes the journal and every photo to a temporary file and returns its location.
    static func export(from store: JournalStore) throws -> URL {
        let journal: Journal = try store.db.read { db in
            let activities = try Row.fetchAll(db, sql: "SELECT name, icon, position, hidden FROM activities ORDER BY position").map {
                ActivityRecord(name: $0["name"], icon: $0["icon"], position: $0["position"], hidden: $0["hidden"])
            }
            let days = try Row.fetchAll(db, sql: "SELECT date, mood, note, highlighted, modified FROM days ORDER BY date").map { row -> DayRecord in
                let date: String = row["date"]
                let names = try String.fetchAll(
                    db,
                    sql: """
                        SELECT a.name FROM day_activities l JOIN activities a ON a.id = l.activity_id
                        WHERE l.date = ? ORDER BY a.position
                        """,
                    arguments: [date]
                )
                let photos = try String.fetchAll(
                    db, sql: "SELECT filename FROM photos WHERE date = ? ORDER BY position", arguments: [date]
                )
                let habits = try String.fetchAll(
                    db,
                    sql: "SELECT h.name FROM day_habits l JOIN habits h ON h.id = l.habit_id WHERE l.date = ? ORDER BY h.position",
                    arguments: [date]
                )
                return DayRecord(
                    date: date, mood: row["mood"], note: row["note"], highlighted: row["highlighted"],
                    modified: row["modified"], activities: names, photos: photos, habits: habits
                )
            }
            let habits = try Row.fetchAll(db, sql: "SELECT name, position, archived FROM habits ORDER BY position").map {
                HabitRecord(name: $0["name"], position: $0["position"], archived: $0["archived"])
            }
            return Journal(exportedAt: Date(), activities: activities, days: days, habits: habits)
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(defaultName())
            .appendingPathExtension(fileExtension)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }

        try handle.write(contentsOf: magic)
        try write("journal.json", try encoder.encode(journal), to: handle)
        for filename in journal.days.flatMap(\.photos) {
            // A photo whose file is missing is left out; the rest of the backup stays usable.
            guard let data = try? Data(contentsOf: PhotoStore.url(filename)) else { continue }
            try write("photos/" + filename, data, to: handle)
        }
        return url
    }

    private static func write(_ name: String, _ data: Data, to handle: FileHandle) throws {
        let nameData = Data(name.utf8)
        try handle.write(contentsOf: withUnsafeBytes(of: UInt32(nameData.count).bigEndian) { Data($0) })
        try handle.write(contentsOf: nameData)
        try handle.write(contentsOf: withUnsafeBytes(of: UInt64(data.count).bigEndian) { Data($0) })
        try handle.write(contentsOf: data)
    }

    // MARK: Import

    /// Merges a backup into the journal. Nothing is deleted: days missing here are added, and a day that
    /// exists in both is replaced only when the backup's copy was edited more recently.
    static func restore(from url: URL, into store: JournalStore) throws -> Summary {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        guard try read(magic.count, from: handle) == magic else { throw Failure.notABackup }
        guard let first = try entry(from: handle), first.name == "journal.json" else { throw Failure.damaged }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let journal = try decoder.decode(Journal.self, from: first.data)

        var summary = Summary()
        var wanted = Set<String>()
        var obsolete: [String] = []

        try store.db.write { db in
            for activity in journal.activities {
                let position = (try Int.fetchOne(db, sql: "SELECT max(position) FROM activities") ?? -1) + 1
                try db.execute(
                    sql: "INSERT OR IGNORE INTO activities (name, icon, position, hidden) VALUES (?, ?, ?, ?)",
                    arguments: [activity.name, activity.icon, position, activity.hidden]
                )
            }
            for habit in journal.habits ?? [] {
                let position = (try Int.fetchOne(db, sql: "SELECT max(position) FROM habits") ?? -1) + 1
                try db.execute(
                    sql: "INSERT OR IGNORE INTO habits (name, position, archived) VALUES (?, ?, ?)",
                    arguments: [habit.name, position, habit.archived]
                )
            }
            var habitIDs: [String: Int64] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, name FROM habits") {
                habitIDs[row["name"] as String] = row["id"] as Int64
            }
            var ids: [String: Int64] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, name FROM activities") {
                ids[row["name"] as String] = row["id"] as Int64
            }

            for day in journal.days {
                let local = try Double.fetchOne(db, sql: "SELECT modified FROM days WHERE date = ?", arguments: [day.date])
                if let local, local >= day.modified {
                    summary.unchanged += 1
                    continue
                }
                if local == nil {
                    summary.added += 1
                } else {
                    summary.updated += 1
                    obsolete += try String.fetchAll(db, sql: "SELECT filename FROM photos WHERE date = ?", arguments: [day.date])
                        .filter { !day.photos.contains($0) }
                }
                try db.execute(
                    sql: """
                        INSERT INTO days (date, mood, note, highlighted, search_text, embedded_model, modified)
                        VALUES (?, ?, ?, ?, '', NULL, ?)
                        ON CONFLICT(date) DO UPDATE SET
                            mood = excluded.mood, note = excluded.note, highlighted = excluded.highlighted,
                            modified = excluded.modified
                        """,
                    arguments: [day.date, min(max(day.mood, 1), 5), day.note, day.highlighted, day.modified]
                )
                try db.execute(sql: "DELETE FROM day_activities WHERE date = ?", arguments: [day.date])
                for name in day.activities {
                    guard let id = ids[name] else { continue }
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO day_activities (date, activity_id) VALUES (?, ?)", arguments: [day.date, id]
                    )
                }
                if let ticked = day.habits {
                    try db.execute(sql: "DELETE FROM day_habits WHERE date = ?", arguments: [day.date])
                    for name in ticked {
                        guard let id = habitIDs[name] else { continue }
                        try db.execute(
                            sql: "INSERT OR IGNORE INTO day_habits (date, habit_id) VALUES (?, ?)", arguments: [day.date, id]
                        )
                    }
                }
                try db.execute(sql: "DELETE FROM photos WHERE date = ?", arguments: [day.date])
                for (position, filename) in day.photos.prefix(PhotoStore.maxPerDay).enumerated() {
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO photos (date, position, filename) VALUES (?, ?, ?)",
                        arguments: [day.date, position, filename]
                    )
                    wanted.insert(filename)
                }
                try JournalStore.refreshSearchText(db, date: day.date)
            }
        }

        // Also repair any day already here whose photo file has gone missing.
        let referenced = try store.db.read { db in try String.fetchAll(db, sql: "SELECT filename FROM photos") }
        for filename in referenced where !FileManager.default.fileExists(atPath: PhotoStore.url(filename).path) {
            wanted.insert(filename)
        }

        // Photo files follow the journal in the archive; keep the ones the journal points at.
        while let item = try entry(from: handle) {
            guard item.name.hasPrefix("photos/") else { continue }
            let filename = String(item.name.dropFirst("photos/".count))
            guard wanted.contains(filename), !filename.contains("/") else { continue }
            if FileManager.default.fileExists(atPath: PhotoStore.url(filename).path) { continue }
            try item.data.write(to: PhotoStore.url(filename), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            summary.photos += 1
        }
        for filename in obsolete where !wanted.contains(filename) {
            PhotoStore.delete(filename)
        }
        store.touch()
        store.onChange?(.everything)
        return summary
    }

    private static func read(_ count: Int, from handle: FileHandle) throws -> Data {
        guard count > 0 else { return Data() }
        guard let data = try handle.read(upToCount: count), data.count == count else { throw Failure.damaged }
        return data
    }

    /// The next archive entry, or nil at the end of the file.
    private static func entry(from handle: FileHandle) throws -> (name: String, data: Data)? {
        guard let head = try handle.read(upToCount: 4), !head.isEmpty else { return nil }
        guard head.count == 4 else { throw Failure.damaged }
        let nameLength = head.reduce(0) { ($0 << 8) | Int($1) }
        guard nameLength > 0, nameLength < 4096 else { throw Failure.damaged }
        guard let name = String(data: try read(nameLength, from: handle), encoding: .utf8) else { throw Failure.damaged }
        let size = try read(8, from: handle).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        guard size < 1 << 31 else { throw Failure.damaged }
        return (name, try read(Int(size), from: handle))
    }
}

/// Hands the exported file to the system's save dialog.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    let url: URL

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}
