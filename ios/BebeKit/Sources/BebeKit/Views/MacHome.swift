#if os(macOS)
import SwiftUI

/// The Mac window: a top bar with views and search, the month on the left,
/// and today plus recent days on the right.
struct MacHome: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var sync: CloudSync
    @Binding var tab: HomeTab
    @Binding var month: Date
    let onOpen: (String) -> Void
    var onVoice: (String) -> Void = { _ in }
    let onSearch: () -> Void
    let onSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider().overlay(Palette.line)
            ScrollView {
                Group {
                    switch tab {
                    case .month: monthPage
                    case .days:
                        VStack(alignment: .leading, spacing: 16) {
                            monthHeader
                            DaysView(month: month, columns: 3, onPick: onOpen)
                        }
                    case .highlights:
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Highlights").font(.system(size: 26, weight: .semibold))
                                .frame(height: 36)
                            HighlightsView(columns: 3, onPick: onOpen)
                        }
                    case .voice:
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Voice notes").font(.system(size: 26, weight: .semibold))
                                .frame(height: 36)
                            VoiceView(onOpen: onVoice)
                        }
                        .frame(maxWidth: 760, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    case .habits:
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Habits").font(.system(size: 26, weight: .semibold))
                                .frame(height: 36)
                            HabitsView(wide: true)
                        }
                        .frame(maxWidth: 1000, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 1500)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Top bar

    private var bar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 14) {
                HStack(spacing: 8) {
                    MoodFace(mood: .good, size: 26)
                    Text("bebe").font(.system(size: 17, weight: .semibold)).fixedSize()
                }
                HStack(spacing: 2) {
                    ForEach(HomeTab.allCases) { option in
                        Button(option.rawValue) { tab = option }
                            .buttonStyle(MacTabStyle(isOn: tab == option, selects: true))
                            .accessibilityAddTraits(tab == option ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            Button(action: onSearch) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                    Text("Search your days").font(.system(size: 14))
                    Spacer(minLength: 0)
                    Text("\u{2318}K")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.edge))
                }
                .foregroundStyle(Palette.gray)
                .padding(.horizontal, 12)
                .frame(minWidth: 200, maxWidth: 440)
                .frame(height: 40)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Palette.edge))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("k", modifiers: .command)
            .accessibilityLabel("Search your days")

            HStack(spacing: 12) {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: sync.status.isHealthy ? "icloud" : "icloud.slash").font(.system(size: 13, weight: .medium))
                    Text(sync.status.label).font(.system(size: 12)).lineLimit(1)
                }
                .foregroundStyle(Palette.gray)
                Button(action: onSettings) {
                    Image(systemName: "person")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.body)
                        .frame(width: 40, height: 40)
                        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(",", modifiers: .command)
                .accessibilityLabel("Settings and account")
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
    }

    // MARK: Month page

    private var monthPage: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                monthHeader
                MonthView(month: month, tile: 64, showsToday: false, onPick: onOpen)
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1.75)

            VStack(alignment: .leading, spacing: 12) {
                TodayCard(onOpen: onOpen)
                voiceCard
                weekCard
                recent
            }
            .frame(minWidth: 320, idealWidth: 420, maxWidth: 480)
        }
    }

    private var monthHeader: some View {
        HStack(spacing: 6) {
            (Text(month.formatted(.dateTime.month(.wide))).fontWeight(.semibold)
                + Text(" " + month.formatted(.dateTime.year())).foregroundColor(Palette.gray))
                .font(.system(size: 26))
            Spacer()
            Button("Today") { month = DayKey.startOfMonth(Date()) }
                .buttonStyle(MacTabStyle(isOn: true, size: 13))
            Button {
                month = DayKey.month(month, offsetBy: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(MacIconStyle())
            .accessibilityLabel("Previous month")
            Button {
                month = DayKey.month(month, offsetBy: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(MacIconStyle())
            .accessibilityLabel("Next month")
        }
    }

    @ViewBuilder
    private var voiceCard: some View {
        let notes = store.voiceNotes(on: DayKey.today)
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Voice notes today").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.gray)
                    Spacer()
                    Button("See all") { tab = .voice }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.body)
                }
                VoiceCard(notes: notes, compact: true, onOpen: onVoice)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
            .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
        }
    }

    @ViewBuilder
    private var weekCard: some View {
        let habits = store.habits()
        if !habits.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Habits this week").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.gray)
                    Spacer()
                    Button("See all") { tab = .habits }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.body)
                }
                HabitWeekGrid(habits: habits, days: store.habitDays(), cell: 24, fontSize: 13)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 16)
        }
    }

    @ViewBuilder
    private var recent: some View {
        let today = DayKey.today
        let entries = store.recentEntries(limit: 3).filter { $0.date != today }.prefix(2)
        if !entries.isEmpty {
            HStack {
                Text("Recent days").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.gray)
                Spacer()
                Button("See all") { tab = .days }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.body)
            }
            .padding(.horizontal, 2)
            .padding(.top, 6)
            ForEach(Array(entries)) { entry in
                DayCard(entry: entry, title: DaysView.title(entry.date)) { onOpen(entry.date) }
            }
        }
    }
}

/// Today, editable in place: mood, habits and a note of any length.
private struct TodayCard: View {
    @EnvironmentObject private var store: JournalStore
    let onOpen: (String) -> Void
    @State private var mood: Mood?
    @State private var note = ""
    @State private var done: Set<Int64> = []
    @State private var loaded: DayEntry?
    @State private var day = ""
    @State private var editingHabits = false

    var body: some View {
        let today = DayKey.today
        let habits = store.habits()
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(loaded == nil ? "How was today?" : "Today").font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(DayKey.long(today)).font(.system(size: 12)).foregroundStyle(Palette.gray)
            }
            HStack(spacing: 4) {
                ForEach(Mood.allCases) { option in
                    Button {
                        mood = option
                    } label: {
                        VStack(spacing: 4) {
                            MoodFace(mood: option, size: 38)
                            Text(option.label)
                                .font(.system(size: 12, weight: mood == option ? .semibold : .medium))
                                .foregroundStyle(mood == option ? Palette.ink : Palette.gray)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(mood == option ? Palette.moodOn : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mood == option ? .isSelected : [])
                }
            }
            if habits.isEmpty {
                Button("Add habits to tick off each day") { editingHabits = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.body)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Habits").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.gray)
                        Spacer()
                        Text("\(done.intersection(Set(habits.map(\.id))).count) of \(habits.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.body)
                        CornerEditButton(label: "Add or remove habits") { editingHabits = true }
                    }
                    HabitChecklist(habits: habits, done: $done, streaks: streaks(habits), rowHeight: 36, fontSize: 14)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Note").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.gray)
                    Spacer()
                    DictationButton(text: $note)
                }
                NoteField(text: $note, fontSize: 14, fixedHeight: 150)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 8)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.edge))
            }
            HStack(spacing: 8) {
                Button("Add activities and photos") { onOpen(today) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.gray)
                    .disabled(isDirty)
                    .opacity(isDirty ? 0.4 : 1)
                Spacer()
                Button(isDirty || loaded == nil ? "Save today" : "Saved", action: save)
                    .buttonStyle(MacPrimaryStyle())
                    .disabled(mood == nil || !isDirty)
                    .opacity(mood == nil || !isDirty ? 0.35 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
        .sheet(isPresented: $editingHabits) {
            HabitsEditor()
                .environmentObject(store)
                .page()
        }
        .onAppear(perform: load)
        .onChange(of: store.revision) {
            // Pick up edits made elsewhere, but never over what is being typed here.
            if !isDirty || day != DayKey.today { load() }
        }
    }

    private var isDirty: Bool {
        if let loaded {
            return mood != loaded.mood || done != loaded.habits
                || note.trimmingCharacters(in: .whitespacesAndNewlines) != loaded.note
        }
        return mood != nil || !done.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func streaks(_ habits: [Habit]) -> [Int64: HabitStreak] {
        let days = store.habitDays()
        return Dictionary(uniqueKeysWithValues: habits.map { ($0.id, JournalStore.streak(days[$0.id] ?? [])) })
    }

    private func load() {
        day = DayKey.today
        loaded = store.entry(on: day)
        mood = loaded?.mood
        note = loaded?.note ?? ""
        done = loaded?.habits ?? []
    }

    private func save() {
        guard let mood else { return }
        let today = DayKey.today
        let existing = store.entry(on: today)
        store.save(
            date: today, mood: mood, note: note,
            activityIDs: Set(existing?.activities.map(\.id) ?? []), highlighted: existing?.highlighted ?? false,
            habitIDs: done
        )
        load()
    }
}

struct MacTabStyle: ButtonStyle {
    var isOn: Bool
    var size: CGFloat = 14
    var selects = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(isOn ? (selects ? Color.white : Palette.ink) : Palette.gray)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, size > 13 ? 14 : 12)
            .frame(height: 36)
            .background(isOn ? (selects ? Palette.accent : Palette.chip) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct MacIconStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.body)
            .frame(width: 36, height: 36)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct MacPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.primaryInk)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Palette.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}
#endif
