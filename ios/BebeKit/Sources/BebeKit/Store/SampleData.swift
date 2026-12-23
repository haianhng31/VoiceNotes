#if DEBUG
import Foundation

/// Fills the journal with varied days so search and the calendar can be tried without weeks of typing.
enum SampleData {
    private static let days: [(mood: Mood, activities: [String], note: String)] = [
        (.good, ["Reading", "Stayed in"], "Storm outside. Blanket, tea, and half a novel in one sitting."),
        (.great, ["Friends", "Exercise"], "Long climbing session, then dumplings with everyone."),
        (.okay, ["Stayed in"], "Slow day. Laundry, a nap, not much else."),
        (.low, ["Work"], "Tired and behind on the release. Went to bed early."),
        (.good, ["Work", "Cooking"], "Shipped the thing I was stuck on. Made soup after."),
        (.great, ["Outdoors", "Friends"], "Beach day. Cold water, warm sand, sunburnt nose."),
        (.rough, ["Work"], "Argued with a teammate in the review and felt awful about it all evening."),
        (.good, ["Writing"], "Wrote for an hour before work. It felt easy for once."),
        (.okay, ["Reading"], "Drizzly and grey. Cancelled plans and read on the couch."),
        (.great, ["Family"], "Video call with mom and grandma. We laughed for an hour."),
        (.low, [], "Could not sleep. Awake until three with my thoughts racing."),
        (.good, ["Exercise", "Outdoors"], "Morning swim, then a long walk home through the park."),
        (.great, ["Travel", "Friends"], "Road trip up the coast. Stopped for pie in a tiny town."),
        (.okay, ["Work"], "Meetings all day. Nothing bad, nothing memorable."),
        (.good, ["Music", "Friends"], "Small concert in a bookshop. The cellist was incredible."),
        (.rough, [], "Got bad news from home and spent the day worrying."),
        (.good, ["Cooking", "Family"], "Cooked a big pot of noodle soup and shared it with the neighbours."),
        (.great, ["Work"], "Got praised in front of the whole team. Proud of this project."),
        (.low, ["Stayed in"], "Caught a cold. Tea, tissues, old films in bed."),
        (.good, ["Reading", "Outdoors"], "Read in the sun on the balcony until the light went."),
        (.okay, ["Exercise"], "Gym felt heavy today but I went anyway."),
        (.great, ["Friends", "Music"], "Karaoke night. Lost my voice, worth it."),
        (.good, ["Writing", "Stayed in"], "Quiet evening in with a new paperback and a draft that is finally working."),
        (.low, ["Work"], "Deadline moved up again. Stressed and snappy."),
    ]

    /// Adds sample entries to the last ten weeks, leaving existing days and a few gaps untouched.
    static func seed(_ store: JournalStore) {
        let activities = Dictionary(uniqueKeysWithValues: store.activities(includingHidden: true).map { ($0.name, $0.id) })
        let calendar = DayKey.calendar
        var index = 0
        for offset in 1...70 {
            guard offset % 5 != 0, let date = calendar.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let key = DayKey.key(date)
            let sample = days[index % days.count]
            index += 1
            guard store.entry(on: key) == nil else { continue }
            store.save(
                date: key, mood: sample.mood, note: sample.note,
                activityIDs: Set(sample.activities.compactMap { activities[$0] }), highlighted: index % 11 == 0
            )
        }
    }
}
#endif
