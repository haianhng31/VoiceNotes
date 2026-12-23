import Foundation

/// Days are keyed by their local calendar date as "yyyy-MM-dd", which sorts and compares as text.
enum DayKey {
    static var calendar: Calendar { Calendar.current }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func key(_ date: Date) -> String { formatter.string(from: date) }

    static func date(_ key: String) -> Date { formatter.date(from: key) ?? Date() }

    static var today: String { key(Date()) }

    /// "Tuesday, Dec 22"
    static func long(_ key: String) -> String {
        date(key).formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// "Tue, Dec 22"
    static func short(_ key: String) -> String {
        date(key).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Tuesday 22 December 2026", spelled out for the search index.
    static func spoken(_ key: String) -> String {
        date(key).formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    static func startOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    static func month(_ start: Date, offsetBy months: Int) -> Date {
        calendar.date(byAdding: .month, value: months, to: start) ?? start
    }

    /// First and last day keys of the month.
    static func bounds(ofMonth start: Date) -> (first: String, last: String) {
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let last = calendar.date(byAdding: .day, value: count - 1, to: start) ?? start
        return (key(start), key(last))
    }

    static var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    struct Cell: Identifiable {
        let id: Int
        let key: String?
        let day: Int
    }

    /// Leading blanks plus one cell per day, laid out for a seven-column grid.
    static func cells(for start: Date) -> [Cell] {
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let weekday = calendar.component(.weekday, from: start)
        let blanks = (weekday - calendar.firstWeekday + 7) % 7
        var cells = (0..<blanks).map { Cell(id: -1 - $0, key: nil, day: 0) }
        for day in 1...count {
            let date = calendar.date(byAdding: .day, value: day - 1, to: start) ?? start
            cells.append(Cell(id: day, key: key(date), day: day))
        }
        return cells
    }
}
