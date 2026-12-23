import SwiftUI

/// One logged day as a River-style card: face, date, note, activity pills and a highlight star.
struct DayCard: View {
    @EnvironmentObject private var store: JournalStore
    let entry: DayEntry
    var title: String
    var snippet: String? = nil
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                MoodFace(mood: entry.mood, size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(entry.mood.label).font(.system(size: 12)).foregroundStyle(Palette.gray)
                }
                Spacer(minLength: 0)
                StarButton(isOn: entry.highlighted) {
                    store.setHighlighted(!entry.highlighted, on: entry.date)
                }
            }
            let text = snippet ?? entry.note
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.body)
                    .lineSpacing(2)
                    .lineLimit(6)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !entry.photos.isEmpty {
                if entry.photos.count < 3 {
                    HStack(spacing: 6) {
                        ForEach(entry.photos, id: \.self) { filename in
                            PhotoThumb(filename: filename, corner: 8)
                                .frame(maxWidth: .infinity)
                                .frame(height: 110)
                        }
                    }
                } else {
                    // Three across, so six photos make two even rows.
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(entry.photos, id: \.self) { filename in
                            PhotoThumb(filename: filename, corner: 8)
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
            if !entry.activities.isEmpty || !entry.habits.isEmpty {
                FlowLayout(spacing: 4) {
                    if !entry.habits.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                            Text(entry.habits.count == 1 ? "1 habit" : "\(entry.habits.count) habits")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(Palette.gray)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    ForEach(entry.activities) { activity in
                        Text(activity.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.gray)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct StarButton: View {
    let isOn: Bool
    var size: CGFloat = 15
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "star.fill" : "star")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isOn ? Palette.star : Palette.gray.opacity(0.6))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "Remove highlight" : "Highlight this day")
    }
}
