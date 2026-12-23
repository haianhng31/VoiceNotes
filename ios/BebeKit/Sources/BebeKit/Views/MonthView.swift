import SwiftUI

/// The month block: a grid of mood tiles, one per day.
struct MonthView: View {
    @EnvironmentObject private var store: JournalStore
    let month: Date
    /// Side of one mood tile; the Mac uses larger tiles than the phone.
    var tile: CGFloat = 40
    var showsToday = true
    /// On the phone, tapping a logged day shows it under the calendar; tapping that card opens it.
    var previewsOnTap = false
    let onPick: (String) -> Void
    var onVoice: ((String) -> Void)? = nil

    private var cellHeight: CGFloat { tile + 16 + (tile > 48 ? 10 : 0) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    @State private var selected: String?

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
                        DayCell(
                            day: cell.day, entry: entries[key], isToday: key == today, isFuture: key > today,
                            isSelected: key == selected, tile: tile, height: cellHeight
                        ) {
                            if previewsOnTap, entries[key] != nil {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    selected = selected == key ? nil : key
                                }
                            } else {
                                onPick(key)
                            }
                        }
                    } else {
                        Color.clear.frame(height: cellHeight)
                    }
                }
            }
            .card(padding: tile > 48 ? 18 : 10)

            if let selected, let entry = entries[selected] {
                DayCard(entry: entry, title: selected == today ? "Today" : DaysView.title(selected)) { onPick(selected) }
            } else if showsToday {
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
        .onChange(of: month) { selected = nil }
    }

    @ViewBuilder
    private func todayCard(entry: DayEntry?, today: String, voices: Int) -> some View {
        if let entry {
            // Once today is logged, show what was written: the note and its photos, as on the Days tab.
            DayCard(entry: entry, title: "Today") { onPick(today) }
        } else {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("How was today?")
                        .font(.system(size: 15, weight: .semibold))
                    Text("\(DayKey.long(today)) is not logged yet")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.gray)
                }
                Spacer(minLength: 8)
                Button("Log today") { onPick(today) }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .card(padding: 12)
        }
    }
}

private struct DayCell: View {
    let day: Int
    let entry: DayEntry?
    let isToday: Bool
    let isFuture: Bool
    var isSelected = false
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
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: corner + 3, style: .continuous)
                            .strokeBorder(Palette.accent, lineWidth: 2)
                            .padding(-4)
                    }
                }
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
