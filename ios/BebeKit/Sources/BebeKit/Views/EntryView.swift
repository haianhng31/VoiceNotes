import PhotosUI
import SwiftUI

/// Log or edit one day: mood, activities, note.
struct EntryView: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @State private var closed = false
    let date: String

    @State private var mood: Mood?
    @State private var note = ""
    @State private var selected: Set<Int64> = []
    @State private var highlighted = false
    @State private var exists = false
    @State private var activities: [Activity] = []
    @State private var confirmingDelete = false
    @State private var photos: [String] = []
    @State private var added: [String] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var viewing: PhotoTarget?
    @State private var saved = false
    @State private var habits: [Habit] = []
    @State private var done: Set<Int64> = []
    @State private var streaks: [Int64: HabitStreak] = [:]
    @State private var writing = false
    @State private var editingHabits = false
    @State private var editingActivities = false
    @State private var openVoice: VoiceTarget?
    @State private var showingPage = false
    @State private var original = Draft()
    @State private var confirmingDiscard = false

    /// Everything the sheet can change, so it can tell whether closing would lose something.
    private struct Draft: Equatable {
        var mood: Mood?
        var note = ""
        var selected: Set<Int64> = []
        var highlighted = false
        var photos: [String] = []
        var done: Set<Int64> = []
    }

    private var draft: Draft {
        Draft(mood: mood, note: note, selected: selected, highlighted: highlighted, photos: photos, done: done)
    }

    private var hasChanges: Bool { draft != original }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") {
                    if hasChanges {
                        confirmingDiscard = true
                    } else {
                        dismiss()
                    }
                }
                    .buttonStyle(TabChipStyle(isOn: false))
                Spacer()
                Button("Save") { save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(mood == nil)
                    .opacity(mood == nil ? 0.35 : 1)
            }
            .overlay(Text(DayKey.long(date)).font(.system(size: 15, weight: .semibold)))
            .padding(.horizontal, Metrics.side)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 12) {
                    moodCard
                    voiceCard
                    habitsCard
                    activitiesCard
                    noteCard
                    photosCard
                    if BebeHost.shared.dayPage != nil {
                        Button {
                            showingPage = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 14, weight: .semibold))
                                Text("Open this day's page").font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(Palette.body)
                            .frame(maxWidth: .infinity)
                            .frame(height: Metrics.control)
                            .background(Palette.chip, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if exists {
                        Button("Delete this day") { confirmingDelete = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.red)
                            .frame(height: Metrics.control)
                    }
                }
                .padding(.horizontal, Metrics.side)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Palette.window.ignoresSafeArea())
        .presentationDetents([.large])
        // A stray swipe down must not throw away what was just written or added.
        .interactiveDismissDisabled(hasChanges)
        .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .onAppear(perform: load)
        .onDisappear(perform: discardUnsaved)
        .onChange(of: picked) { importPicked() }
        .cover(item: $viewing) { target in
            PhotoViewer(filename: target.filename)
        }
        .cover(isPresented: $writing) {
            NotePage(text: $note, date: date, mood: mood)
        }
        .sheet(item: $openVoice) { target in
            if let editor = BebeHost.shared.voiceEditor?(target.id) {
                editor
            } else {
                VoiceDetail(id: target.id)
                    .environmentObject(store)
                    .page()
            }
        }
        .cover(isPresented: $showingPage) {
            if let page = BebeHost.shared.dayPage?(date) {
                page
            }
        }
        .sheet(isPresented: $editingActivities, onDismiss: { activities = store.activities() }) {
            ActivitiesEditor()
                .environmentObject(store)
                .page()
        }
        .sheet(isPresented: $editingHabits, onDismiss: loadHabits) {
            HabitsEditor()
                .environmentObject(store)
                .page()
        }
        .confirmationDialog("Delete this day?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                closed = true
                store.delete(date: date)
                dismiss()
            }
        } message: {
            Text("The mood, activities, note and photos for \(DayKey.long(date)) will be removed.")
        }
    }

    private var moodCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mood").sectionLabel()
                Spacer()
                Button {
                    highlighted.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: highlighted ? "star.fill" : "star")
                            .foregroundStyle(highlighted ? Palette.star : Palette.gray)
                        Text(highlighted ? "Highlighted" : "Highlight")
                            .foregroundStyle(highlighted ? Palette.ink : Palette.gray)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(highlighted ? "Remove highlight" : "Highlight this day")
            }
            .padding(.horizontal, 6)
            HStack(spacing: 2) {
                ForEach(Mood.allCases) { option in
                    Button {
                        mood = option
                    } label: {
                        VStack(spacing: 2) {
                            MoodFace(mood: option, size: 48)
                            Text(option.label)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(mood == option ? Palette.ink : Palette.gray)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            mood == option ? Palette.moodOn : .clear,
                            in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mood == option ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 10)
    }

    private var activitiesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Activities").sectionLabel()
                Spacer()
                CornerEditButton(label: "Add or remove activities") { editingActivities = true }
            }
            FlowLayout(spacing: 6) {
                ForEach(activities) { activity in
                    ActivityChip(activity: activity, isOn: selected.contains(activity.id)) {
                        if selected.contains(activity.id) {
                            selected.remove(activity.id)
                        } else {
                            selected.insert(activity.id)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private var voiceCard: some View {
        let notes = store.voiceNotes(on: date)
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Voice notes").sectionLabel()
                    Spacer()
                    Text(notes.count == 1 ? "1 note" : "\(notes.count) notes").font(.system(size: 13)).foregroundStyle(Palette.gray)
                }
                VoiceCard(notes: notes) { openVoice = VoiceTarget(id: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 2)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
            .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
        }
    }

    @ViewBuilder
    private var habitsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Habits").sectionLabel()
                Spacer()
                if habits.isEmpty {
                    EmptyView()
                } else {
                    Text("\(done.intersection(Set(habits.map(\.id))).count) of \(habits.count)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.body)
                }
                CornerEditButton(label: "Add or remove habits") { editingHabits = true }
            }
            if habits.isEmpty {
                Button("Add habits to tick off each day") { editingHabits = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.body)
                    .frame(height: 36)
            } else {
                HabitChecklist(habits: habits, done: $done, streaks: streaks, rowHeight: 42)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Note").sectionLabel()
                Spacer()
                DictationButton(text: $note)
                Button {
                    writing = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.body)
                        .frame(width: 32, height: 32)
                        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Write on a full page")
            }
            NoteField(text: $note)
                .padding(.horizontal, -5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var photosCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Photos").sectionLabel()
                Spacer()
                Text("\(photos.count) of \(PhotoStore.maxPerDay)").font(.system(size: 13)).foregroundStyle(Palette.gray)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(photos, id: \.self) { filename in
                    PhotoThumb(filename: filename)
                        .aspectRatio(1, contentMode: .fit)
                        .onTapGesture { viewing = PhotoTarget(filename: filename) }
                        .overlay(alignment: .topTrailing) {
                            Button {
                                photos.removeAll { $0 == filename }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Color.black.opacity(0.6), in: Circle())
                                    .padding(4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove photo")
                        }
                }
                if photos.count < PhotoStore.maxPerDay {
                    PhotosPicker(
                        selection: $picked, maxSelectionCount: PhotoStore.maxPerDay - photos.count, matching: .images
                    ) {
                        // A square the size of a photo tile, whatever the grid's column width is.
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.chip)
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                VStack(spacing: 4) {
                                    Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                                    Text("Add").font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(Palette.body)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add photos")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Copies each picked photo into the journal's own storage.
    private func importPicked() {
        let items = picked
        guard !items.isEmpty else { return }
        picked = []
        Task {
            for item in items where photos.count < PhotoStore.maxPerDay {
                if let data = try? await item.loadTransferable(type: Data.self), let filename = PhotoStore.save(data) {
                    photos.append(filename)
                    added.append(filename)
                }
            }
        }
    }

    /// Removes copies made in this sheet that did not end up saved with the day.
    private func discardUnsaved() {
        for filename in added where !saved || !photos.contains(filename) {
            PhotoStore.delete(filename)
        }
    }

    private func loadHabits() {
        habits = store.habits()
        let days = store.habitDays()
        streaks = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, JournalStore.streak(days[$0.id] ?? [])) })
    }

    private func load() {
        activities = store.activities()
        loadHabits()
        guard let entry = store.entry(on: date) else { return }
        done = entry.habits
        photos = entry.photos
        exists = true
        mood = entry.mood
        note = entry.note
        highlighted = entry.highlighted
        selected = Set(entry.activities.map(\.id))
        original = draft
    }

    private func save() {
        guard let mood, !closed else { return }
        store.save(
            date: date, mood: mood, note: note, activityIDs: selected, highlighted: highlighted,
            photos: photos, habitIDs: done
        )
        saved = true
        dismiss()
    }
}

struct ActivityChip: View {
    let activity: Activity
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: activity.icon).font(.system(size: 13, weight: .semibold))
                Text(activity.name).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(isOn ? Color.white : Palette.body)
            .padding(.horizontal, 12)
            .frame(height: Metrics.control)
            .background(isOn ? Palette.accent : Palette.chip, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
