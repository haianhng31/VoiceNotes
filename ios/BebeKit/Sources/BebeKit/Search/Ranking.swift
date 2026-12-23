import Foundation

enum Ranking {
    /// Reciprocal rank fusion: each list votes 1 / (60 + rank) for its items. Ties keep first-seen order.
    static func merge(_ lists: [[String]], limit: Int) -> [String] {
        var scores: [String: Double] = [:]
        var order: [String] = []
        for list in lists {
            for (rank, id) in list.enumerated() {
                if scores[id] == nil {
                    order.append(id)
                }
                scores[id, default: 0] += 1 / Double(60 + rank)
            }
        }
        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let sorted = order.sorted { a, b in
            let left = scores[a] ?? 0
            let right = scores[b] ?? 0
            return left != right ? left > right : (position[a] ?? 0) < (position[b] ?? 0)
        }
        return Array(sorted.prefix(limit))
    }
}
