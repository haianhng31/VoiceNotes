import SwiftUI

/// Add activities, and hide or bring back the ones you do not use.
struct ActivitiesEditor: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "star"

    static let icons = [
        "star", "book", "house", "person.2", "heart", "briefcase", "dumbbell", "frying.pan",
        "pencil", "leaf", "music.note", "airplane", "moon", "cup.and.saucer", "gamecontroller", "film",
        "paintbrush", "camera", "cart", "pawprint", "bicycle", "figure.walk", "graduationcap", "bed.double",
    ]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 8)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Activities").font(.system(size: 22, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, Metrics.side)
            .padding(.vertical, 12)

            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("New activity").sectionLabel()
                        TextField("Name, for example Gardening", text: $name)
                            .textFieldStyle(.plain)
                            .font(.system(size: 16))
                            .padding(.horizontal, 12)
                            .frame(height: Metrics.control)
                            .background(Palette.window, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(Self.icons, id: \.self) { symbol in
                                Button {
                                    icon = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(icon == symbol ? Color.white : Palette.body)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(
                                            icon == symbol ? Palette.accent : Palette.chip,
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(symbol)
                            }
                        }
                        Button("Add activity") {
                            store.addActivity(name: name, icon: icon)
                            name = ""
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(trimmed.isEmpty)
                        .opacity(trimmed.isEmpty ? 0.35 : 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your activities").sectionLabel().padding(.bottom, 4)
                        ForEach(store.activities(includingHidden: true)) { activity in
                            HStack(spacing: 10) {
                                Image(systemName: activity.icon)
                                    .font(.system(size: 15, weight: .medium))
                                    .frame(width: 24)
                                Text(activity.name).font(.system(size: 15))
                                Spacer()
                                Button {
                                    store.setActivity(activity.id, hidden: !activity.hidden)
                                } label: {
                                    Image(systemName: activity.hidden ? "eye.slash" : "eye")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(Palette.gray)
                                        .frame(width: Metrics.control, height: 40)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(activity.hidden ? "Show \(activity.name)" : "Hide \(activity.name)")
                            }
                            .foregroundStyle(activity.hidden ? Palette.gray : Palette.ink)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                .padding(.horizontal, Metrics.side)
                .padding(.bottom, 24)
            }
        }
        .background(Palette.window.ignoresSafeArea())
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}
