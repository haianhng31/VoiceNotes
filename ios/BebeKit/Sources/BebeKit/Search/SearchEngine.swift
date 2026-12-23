import Foundation
import GRDB

struct SearchResults: Equatable {
    /// Days that contain every word of the query.
    var matches: [DayEntry] = []
    /// Days found by meaning or by some of the words.
    var similar: [DayEntry] = []

    var isEmpty: Bool { matches.isEmpty && similar.isEmpty }
}

/// Runs a query the way River does: word lookups from the FTS index, fused with meaning matches
/// when a query vector is available.
enum SearchEngine {
    static let limit = 30

    /// Word-only search. Returns at once; safe to call on every keystroke.
    static func searchText(_ query: String, filter: SearchFilter, in store: JournalStore) -> SearchResults {
        search(query, filter: filter, meaning: nil, in: store)
    }

    /// `meaning` lists day keys already ranked by vector similarity (empty until the model is ready).
    static func search(_ query: String, filter: SearchFilter, meaning: [String]?, in store: JournalStore) -> SearchResults {
        store.read { db -> SearchResults in
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                guard !filter.isEmpty else { return SearchResults() }
                return SearchResults(matches: try browse(db, filter: filter), similar: [])
            }
            let terms = TextIndex.terms(trimmed)
            let everyWord = try TextIndex.matches(db, terms, everyWord: true, filter: filter, limit: limit * 2)
            let someWords = try TextIndex.matches(
                db, terms.count > 1 ? TextIndex.uncommon(db, terms) : [], everyWord: false, filter: filter, limit: limit * 2
            )
            let best = Ranking.merge([everyWord, meaning ?? []], limit: limit)
            let rest = Ranking.merge([someWords], limit: limit).filter { !best.contains($0) }
            let ordered = Array((best + rest).prefix(limit))
            let entries = try load(db, ordered)
            let exact = Set(everyWord)
            return SearchResults(
                matches: entries.filter { exact.contains($0.date) },
                similar: entries.filter { !exact.contains($0.date) }
            )
        } ?? SearchResults()
    }

    /// No query, only filters: every day that passes them, newest first.
    private static func browse(_ db: Database, filter: SearchFilter) throws -> [DayEntry] {
        let filtered = filter.sql()
        let dates = try String.fetchAll(
            db,
            sql: "SELECT date FROM days WHERE \(filtered.conditions.joined(separator: " AND ")) ORDER BY date DESC LIMIT \(limit * 4)",
            arguments: StatementArguments(filtered.arguments)
        )
        return try load(db, dates)
    }

    /// Loads entries and keeps the given order.
    private static func load(_ db: Database, _ dates: [String]) throws -> [DayEntry] {
        guard !dates.isEmpty else { return [] }
        let list = dates.map { "'\($0)'" }.joined(separator: ",")
        let found = try JournalStore.entries(db, "WHERE date IN (\(list))")
        let byDate = Dictionary(uniqueKeysWithValues: found.map { ($0.date, $0) })
        return dates.compactMap { byDate[$0] }
    }
}
