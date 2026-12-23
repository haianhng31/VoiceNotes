import SwiftUI

/// The month's logged days as a two-column grid of cards, newest first.
struct DaysView: View {
    @EnvironmentObject private var store: JournalStore
    let month: Date
    var columns = 2
    let onPick: (String) -> Void

    var body: some View {
        let entries = store.entries(inMonth: month).values.sorted { $0.date > $1.date }
        if entries.isEmpty {
            EmptyNote(symbol: "square.grid.2x2", title: "No days logged this month", detail: "Tap the pencil to log today.")
        } else {
            HStack(alignment: .top, spacing: 10) {
                ForEach(0..<columns, id: \.self) { column in
                    LazyVStack(spacing: 10) {
                        ForEach(entries.indices.filter { $0 % columns == column }, id: \.self) { index in
                            let entry = entries[index]
                            DayCard(entry: entry, title: Self.title(entry.date)) { onPick(entry.date) }
                        }
                    }
                }
            }
        }
    }

    /// "Mon 21"
    static func title(_ key: String) -> String {
        DayKey.date(key).formatted(.dateTime.weekday(.abbreviated).day())
    }
}

/// Every highlighted day, newest first.
struct HighlightsView: View {
    @EnvironmentObject private var store: JournalStore
    var columns = 1
    let onPick: (String) -> Void

    var body: some View {
        let entries = store.highlightedEntries()
        if entries.isEmpty {
            EmptyNote(symbol: "star", title: "No highlights yet", detail: "Star a day that matters and it will be kept here.")
        } else {
            HStack(alignment: .top, spacing: 10) {
                ForEach(0..<columns, id: \.self) { column in
                    LazyVStack(spacing: 10) {
                        ForEach(entries.indices.filter { $0 % columns == column }, id: \.self) { index in
                            let entry = entries[index]
                            DayCard(entry: entry, title: Self.title(entry.date)) { onPick(entry.date) }
                        }
                    }
                }
            }
        }
    }

    /// "Tue, Dec 22, 2026"
    static func title(_ key: String) -> String {
        DayKey.date(key).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }
}

struct EmptyNote: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(Palette.gray)
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(detail).font(.system(size: 13)).foregroundStyle(Palette.gray).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .card()
    }
}
