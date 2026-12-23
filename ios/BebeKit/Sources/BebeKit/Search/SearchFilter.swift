import Foundation
import GRDB

enum DateRange: String, CaseIterable, Identifiable {
    case all = "All time"
    case month = "This month"
    case quarter = "Last 3 months"
    case year = "This year"

    var id: String { rawValue }

    /// Inclusive day keys, or nil for no limit.
    var bounds: (from: String, to: String)? {
        let calendar = DayKey.calendar
        let now = Date()
        switch self {
        case .all:
            return nil
        case .month:
            return (DayKey.key(DayKey.startOfMonth(now)), DayKey.key(now))
        case .quarter:
            let start = calendar.date(byAdding: .month, value: -3, to: now) ?? now
            return (DayKey.key(start), DayKey.key(now))
        case .year:
            let start = calendar.date(from: calendar.dateComponents([.year], from: now)) ?? now
            return (DayKey.key(start), DayKey.key(now))
        }
    }
}

/// Narrows a search by mood, activity and date. Applied as SQL to both the word and the meaning lookup,
/// the way River filters by tag and kind.
struct SearchFilter: Equatable {
    var mood: Mood?
    var activity: Activity?
    var range = DateRange.all

    var isEmpty: Bool { mood == nil && activity == nil && range == .all }

    /// SQL conditions on the `days` table plus their named arguments.
    func sql(table: String = "days") -> (conditions: [String], arguments: [String: (any DatabaseValueConvertible)?]) {
        var conditions: [String] = []
        var arguments: [String: (any DatabaseValueConvertible)?] = [:]
        if let mood {
            conditions.append("\(table).mood = :filterMood")
            arguments["filterMood"] = mood.rawValue
        }
        if let activity {
            conditions.append(
                "\(table).date IN (SELECT date FROM day_activities WHERE activity_id = :filterActivity)"
            )
            arguments["filterActivity"] = activity.id
        }
        if let bounds = range.bounds {
            conditions.append("\(table).date BETWEEN :filterFrom AND :filterTo")
            arguments["filterFrom"] = bounds.from
            arguments["filterTo"] = bounds.to
        }
        return (conditions, arguments)
    }
}
