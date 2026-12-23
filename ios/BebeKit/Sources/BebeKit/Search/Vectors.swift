import Accelerate
import CryptoKit
import Foundation
import GRDB

/// Vector storage and the brute-force nearest scan, as in River: unit vectors packed as 16-bit floats,
/// compared with an Accelerate dot product. A journal is a few thousand vectors, so a full scan is fast.
enum Vectors {
    struct Match: Equatable {
        let date: String
        let score: Float
    }

    static func normalised(_ vector: [Float]) -> [Float]? {
        let sum = vector.reduce(0.0) { $0 + Double($1) * Double($1) }
        guard sum.isFinite, sum > 0 else { return nil }
        let length = sum.squareRoot()
        return vector.map { Float(Double($0) / length) }
    }

    static func pack(_ vector: [Float]) -> Data? {
        normalised(vector).map { unit in
            unit.map { Float16($0) }.withUnsafeBytes { Data($0) }
        }
    }

    static func unpack(_ data: Data) -> [Float] {
        data.withUnsafeBytes { bytes in
            (0..<bytes.count / 2).map { Float(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Float16.self)) }
        }
    }

    static func dot(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var score: Float = 0
        vDSP_dotpr(a, 1, b, 1, &score, vDSP_Length(a.count))
        return score
    }

    static func fingerprint(_ text: String) -> Data {
        Data(SHA256.hash(data: Data(text.utf8)))
    }

    /// Every stored vector of the model as (day, unit vector).
    static func all(_ db: Database, model: String) throws -> [(date: String, vector: [Float])] {
        try Row.fetchAll(db, sql: "SELECT date, vector FROM vectors WHERE model = ?", arguments: [model]).map {
            (date: $0["date"] as String, vector: unpack($0["vector"] as Data))
        }
    }

    static func vector(_ db: Database, date: String, model: String) throws -> [Float]? {
        try Data.fetchOne(
            db, sql: "SELECT vector FROM vectors WHERE date = ? AND model = ? ORDER BY position LIMIT 1", arguments: [date, model]
        ).map(unpack)
    }

    /// Days closest to the query, best first, after the filter.
    static func nearest(
        _ db: Database, to query: [Float], model: String, filter: SearchFilter, limit: Int
    ) throws -> [Match] {
        guard limit > 0, let query = normalised(query) else { return [] }
        let filtered = filter.sql()
        var arguments = filtered.arguments
        arguments["model"] = model
        let conditions = (["vectors.model = :model"] + filtered.conditions).joined(separator: " AND ")
        let rows = try Row.fetchCursor(
            db,
            sql: "SELECT vectors.date AS date, vectors.vector AS vector FROM vectors JOIN days ON days.date = vectors.date WHERE \(conditions)",
            arguments: StatementArguments(arguments)
        )
        var best: [String: Float] = [:]
        while let row = try rows.next() {
            let data: Data = row["vector"]
            guard data.count == query.count * 2 else { continue }
            let score = dot(unpack(data), query)
            let date: String = row["date"]
            if let held = best[date], held >= score { continue }
            best[date] = score
        }
        return best
            .map { Match(date: $0.key, score: $0.value) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.date > $1.date }
            .prefix(limit)
            .map { $0 }
    }
}
