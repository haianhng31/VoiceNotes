import SwiftUI

/// Tick boxes for the day's habits, each with its current streak.
struct HabitChecklist: View {
    let habits: [Habit]
    @Binding var done: Set<Int64>
    var streaks: [Int64: HabitStreak] = [:]
    var rowHeight: CGFloat = 44
    var fontSize: CGFloat = 15

    var body: some View {
        VStack(spacing: 0) {
            ForEach(habits) { habit in
                let isOn = done.contains(habit.id)
                Button {
                    if isOn {
                        done.remove(habit.id)
                    } else {
                        done.insert(habit.id)
                    }
                } label: {
                    HStack(spacing: 10) {
                        HabitBox(isOn: isOn)
                        Text(habit.name)
                            .font(.system(size: fontSize, weight: .medium))
                            .foregroundStyle(isOn ? Palette.ink : Palette.body)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if let streak = streaks[habit.id], streak.current > 0 {
                            StreakLabel(days: streak.current)
                        }
                    }
                    .frame(height: rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(habit.name)
                .accessibilityValue(isOn ? "Done" : "Not done")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

struct HabitBox: View {
    let isOn: Bool
    var size: CGFloat = 24

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(isOn ? Palette.confirm : Palette.card)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
                } else {
                    RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(Color(hex: 0x8E8E93), lineWidth: 1.8)
                }
            }
            .frame(width: size, height: size)
    }
}

struct StreakLabel: View {
    let days: Int
    var strong = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame").font(.system(size: strong ? 13 : 11, weight: .medium))
            Text(days == 1 ? "1 day" : "\(days) days")
                .font(.system(size: strong ? 14 : 12, weight: strong ? .semibold : .medium))
        }
        .foregroundStyle(strong && days > 0 ? Palette.ink : Palette.gray)
        .fixedSize()
    }
}

/// One row per habit, one box per day of the current week.
struct HabitWeekGrid: View {
    let habits: [Habit]
    let days: [Int64: Set<String>]
    var cell: CGFloat = 26
    var fontSize: CGFloat = 14

    static var week: [String] {
        let calendar = DayKey.calendar
        let start = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return (0..<7).map { DayKey.key(calendar.date(byAdding: .day, value: $0, to: start) ?? start) }
    }

    var body: some View {
        let week = Self.week
        let today = DayKey.today
        let symbols = DayKey.weekdaySymbols
        Grid(horizontalSpacing: 5, verticalSpacing: 8) {
            GridRow {
                Color.clear.frame(height: 1)
                ForEach(Array(week.enumerated()), id: \.offset) { index, key in
                    Text(symbols[index])
                        .font(.system(size: 11, weight: key == today ? .bold : .semibold))
                        .foregroundStyle(key == today ? Palette.ink : Palette.gray)
                        .frame(width: cell)
                }
            }
            ForEach(habits) { habit in
                GridRow {
                    Text(habit.name)
                        .font(.system(size: fontSize, weight: .medium))
                        .foregroundStyle(Palette.body)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(week, id: \.self) { key in
                        box(done: days[habit.id]?.contains(key) == true, key: key, today: today)
                            .accessibilityLabel("\(habit.name), \(DayKey.short(key))")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func box(done: Bool, key: String, today: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack {
            if done {
                shape.fill(Palette.confirm)
                Image(systemName: "checkmark").font(.system(size: cell * 0.45, weight: .bold)).foregroundStyle(.white)
            } else {
                shape.fill(key > today ? Color(hex: 0xF7F7F8) : Palette.chip)
            }
        }
        .frame(width: cell, height: cell)
        .overlay {
            if key == today {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.ink, lineWidth: 1.6).padding(-3)
            }
        }
        .accessibilityValue(done ? "Done" : (key > today ? "Not yet" : "Not done"))
    }
}

/// The Habits tab: this week at a glance and each habit's streak.
struct HabitsView: View {
    @EnvironmentObject private var store: JournalStore
    @State private var editing = false
    /// Side by side on the Mac, stacked on the phone.
    var wide = false

    var body: some View {
        let habits = store.habits()
        let days = store.habitDays()
        Group {
            if habits.isEmpty {
                VStack(spacing: 12) {
                    EmptyNote(
                        symbol: "checklist", title: "No habits yet",
                        detail: "Add the things you want to do every day, then tick them off when you log."
                    )
                    editButton(title: "Add habits")
                }
            } else if wide {
                HStack(alignment: .top, spacing: 16) {
                    weekCard(habits, days)
                    VStack(spacing: 12) {
                        streakCard(habits, days)
                        editButton(title: "Add or edit habits")
                    }
                }
            } else {
                VStack(spacing: 12) {
                    weekCard(habits, days)
                    streakCard(habits, days)
                    editButton(title: "Add or edit habits")
                }
            }
        }
        .sheet(isPresented: $editing) {
            HabitsEditor()
                .environmentObject(store)
                .page()
        }
    }

    private func weekCard(_ habits: [Habit], _ days: [Int64: Set<String>]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("This week").sectionLabel()
                Spacer()
                Text(Self.range).font(.system(size: 13)).foregroundStyle(Palette.gray)
            }
            HabitWeekGrid(habits: habits, days: days)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func streakCard(_ habits: [Habit], _ days: [Int64: Set<String>]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Streaks").sectionLabel().padding(.bottom, 2)
            ForEach(habits) { habit in
                let streak = JournalStore.streak(days[habit.id] ?? [])
                HStack(spacing: 10) {
                    Text(habit.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.body).lineLimit(1)
                    Spacer(minLength: 8)
                    Text("best \(streak.best)").font(.system(size: 13)).foregroundStyle(Palette.gray).fixedSize()
                    StreakLabel(days: streak.current, strong: true).frame(minWidth: 72, alignment: .trailing)
                }
                .frame(height: 46)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func editButton(title: String) -> some View {
        Button {
            editing = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold))
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Palette.body)
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.control)
            .background(Palette.chip, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "Dec 20 – 26"
    static var range: String {
        let week = HabitWeekGrid.week
        guard let first = week.first, let last = week.last else { return "" }
        let start = DayKey.date(first).formatted(.dateTime.month(.abbreviated).day())
        let sameMonth = first.prefix(7) == last.prefix(7)
        let end = DayKey.date(last).formatted(sameMonth ? .dateTime.day() : .dateTime.month(.abbreviated).day())
        return "\(start) – \(end)"
    }
}

/// Add habits, and archive or bring back the ones you no longer track.
struct HabitsEditor: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Habits").font(.system(size: 22, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, Metrics.side)
            .padding(.vertical, 12)

            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("New habit").sectionLabel()
                        TextField("For example, Read 20 minutes", text: $name)
                            .textFieldStyle(.plain)
                            .font(.system(size: 16))
                            .padding(.horizontal, 12)
                            .frame(height: Metrics.control)
                            .background(Palette.window, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
                            .onSubmit(add)
                        Button("Add habit", action: add)
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(trimmed.isEmpty)
                            .opacity(trimmed.isEmpty ? 0.35 : 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()

                    let habits = store.habits(includingArchived: true)
                    if !habits.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your habits").sectionLabel().padding(.bottom, 4)
                            ForEach(habits) { habit in
                                HStack(spacing: 10) {
                                    Text(habit.name).font(.system(size: 15))
                                    if habit.archived {
                                        Text("Archived").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.gray)
                                    }
                                    Spacer()
                                    Button {
                                        store.setHabit(habit.id, archived: !habit.archived)
                                    } label: {
                                        Image(systemName: habit.archived ? "arrow.uturn.backward" : "archivebox")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(Palette.gray)
                                            .frame(width: Metrics.control, height: 40)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(habit.archived ? "Bring back \(habit.name)" : "Archive \(habit.name)")
                                }
                                .foregroundStyle(habit.archived ? Palette.gray : Palette.ink)
                            }
                            Text("Archiving keeps a habit's history but stops offering it when you log.")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.gray)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }
                .padding(.horizontal, Metrics.side)
                .padding(.bottom, 24)
            }
        }
        .background(Palette.window.ignoresSafeArea())
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        guard !trimmed.isEmpty else { return }
        store.addHabit(name: name)
        name = ""
    }
}
