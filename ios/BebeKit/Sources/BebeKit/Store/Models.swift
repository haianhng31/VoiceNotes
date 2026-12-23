import Foundation

struct Activity: Identifiable, Hashable {
    var id: Int64
    var name: String
    var icon: String
    var hidden = false
}

/// Something the user wants to do every day and ticks off when logging.
struct Habit: Identifiable, Hashable {
    var id: Int64
    var name: String
    var archived = false
}

struct HabitStreak: Equatable {
    var current = 0
    var best = 0
}

struct DayEntry: Identifiable, Equatable {
    var date: String
    var mood: Mood
    var note: String
    var highlighted: Bool
    var activities: [Activity]
    var photos: [String] = []
    /// Ids of the habits ticked on this day.
    var habits: Set<Int64> = []

    var id: String { date }
}
