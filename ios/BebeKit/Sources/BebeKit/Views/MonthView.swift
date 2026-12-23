import SwiftUI

/// The month block: a grid of mood tiles, one per day.
struct MonthView: View {
    @EnvironmentObject private var store: JournalStore
    let month: Date
    /// Side of one mood tile; the Mac uses larger tiles than the phone.
    var tile: CGFloat = 40
    var showsToday = true
    let onPick: (String) -> Void
    var onVoice: ((String) -> Void)? = nil

    private var cellHeight: CGFloat { tile + 16 + (tile > 48 ? 10 : 0) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let entries = store.entries(inMonth: month)
        let today = DayKey.today
        VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: tile > 48 ? 10 : 6) {
                ForEach(Array(DayKey.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.gray)
                        .padding(.bottom, 2)
                }
                ForEach(DayKey.cells(for: month)) { cell in
                    if let key = cell.key {
                        DayCell(day: cell.day, entry: entries[key], isToday: key == today, isFuture: key > today, tile: tile, height: cellHeight) {
                            onPick(key)
                        }
                    } else {
                        Color.clear.frame(height: cellHeight)
                    }
                }
            }
            .card(padding: tile > 48 ? 18 : 10)

            if showsToday {
                let voices = store.voiceNotes(on: today)
                todayCard(entry: store.entry(on: today), today: today, voices: voices.count)
                if let onVoice, let latest = voices.last {
                    VoiceRow(note: latest, compact: true) { onVoice(latest.id) }
                        .padding(.horizontal, 14)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
                        .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
                }
            }
        }
    }

    @ViewBuilder
    private func todayCard(entry: DayEntry?, today: String, voices: Int) -> some View {
        let habits = entry?.habits.count ?? 0
        let parts: [String?] = [
            voices == 0 ? nil : (voices == 1 ? "1 voice note" : "\(voices) voice notes"),
            habits == 0 ? nil : (habits == 1 ? "1 habit" : "\(habits) habits"),
        ]
        let counts = parts.compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 12) {
            if let entry {
                MoodFace(mood: entry.mood, size: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry == nil ? "How was today?" : "Today was \(entry!.mood.label.lowercased())")
                    .font(.system(size: 15, weight: .semibold))
                Text(entry == nil ? "\(DayKey.long(today)) is not logged yet" : (counts.isEmpty ? DayKey.long(today) : counts))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.gray)
            }
            Spacer(minLength: 8)
            Button(entry == nil ? "Log today" : "Open") { onPick(today) }
                .buttonStyle(PrimaryButtonStyle())
        }
        .card(padding: 12)
    }
}

private struct DayCell: View {
    let day: Int
    let entry: DayEntry?
    let isToday: Bool
    let isFuture: Bool
    var tile: CGFloat = 40
    var height: CGFloat = 56
    let action: () -> Void

    private var corner: CGFloat { tile * 0.3 }

    var body: some View {
        Button(action: action) {
            VStack(spacing: tile > 48 ? 5 : 2) {
                face
                Text("\(day)")
                    .font(.system(size: tile > 48 ? 13 : 12, weight: isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? Palette.ink : Palette.gray)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(Text(label))
    }

    @ViewBuilder
    private var face: some View {
        if let entry {
            MoodFace(mood: entry.mood, size: tile, tile: true)
                .overlay(alignment: .topTrailing) {
                    if entry.highlighted {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Palette.star)
                            .padding(3)
                            .background(Palette.card, in: Circle())
                            .offset(x: 4, y: -4)
                    }
                }
        } else if isToday {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Palette.ink, lineWidth: 1.8)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay(Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink))
                .frame(width: tile, height: tile)
        } else {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Palette.future)
                .frame(width: tile, height: tile)
        }
    }

    private var label: String {
        if let entry { return "Day \(day), \(entry.mood.label)\(entry.highlighted ? ", highlighted" : "")" }
        return isToday ? "Day \(day), today, not logged" : "Day \(day), not logged"
    }
}
