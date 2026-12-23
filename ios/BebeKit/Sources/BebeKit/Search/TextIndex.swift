import Foundation
import GRDB

/// Word search over the FTS5 index. Same approach as River: one lookup that needs every word,
/// and a looser one that needs at least half of the uncommon words.
enum TextIndex {
    /// Quoted FTS terms; the last word is a prefix so results appear while typing.
    static func terms(_ query: String) -> [String] {
        let words = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { "\"\($0)\"" }
        guard let last = words.last else { return [] }
        return words.dropLast() + [last + "*"]
    }

    /// Terms held by at most a quarter of the days (or three days in a small journal).
    static func uncommon(_ db: Database, _ terms: [String]) throws -> [String] {
        let total = try Int.fetchOne(db, sql: "SELECT count(*) FROM days") ?? 0
        let limit = max(total / 4, 3)
        return try terms.filter { term in
            let holders = try Int.fetchOne(
                db, sql: "SELECT count(*) FROM days_fts WHERE days_fts MATCH ?", arguments: [term]
            ) ?? 0
            return holders <= limit
        }
    }

    /// An FTS expression that matches when at least half of the terms are present.
    static func atLeastHalf(of terms: [String]) -> String {
        func groups(from start: Int, of size: Int) -> [[String]] {
            if size == 0 { return [[]] }
            guard terms.count - start >= size else { return [] }
            return groups(from: start + 1, of: size - 1).map { [terms[start]] + $0 } + groups(from: start + 1, of: size)
        }
        return groups(from: 0, of: (terms.count + 1) / 2)
            .map { "(" + $0.joined(separator: " AND ") + ")" }
            .joined(separator: " OR ")
    }

    /// Day keys matching the terms, best first.
    static func matches(
        _ db: Database, _ terms: [String], everyWord: Bool, filter: SearchFilter, limit: Int
    ) throws -> [String] {
        guard limit > 0, !terms.isEmpty else { return [] }
        let pattern = everyWord ? terms.joined(separator: " AND ") : atLeastHalf(of: Array(terms.prefix(8)))
        let filtered = filter.sql()
        var arguments = filtered.arguments
        arguments["pattern"] = pattern
        arguments["limit"] = limit
        let conditions = (["days_fts MATCH :pattern"] + filtered.conditions).joined(separator: " AND ")
        return try String.fetchAll(
            db,
            sql: """
                SELECT days.date FROM days_fts JOIN days ON days.rowid = days_fts.rowid
                WHERE \(conditions) ORDER BY days_fts.rank, days.date DESC LIMIT :limit
                """,
            arguments: StatementArguments(arguments)
        )
    }
}
