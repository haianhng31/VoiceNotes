import BebeKit
import SwiftData
import SwiftUI

/// Connects the recorder half of the app to the journal: it hands the journal its screens for voice
/// notes, the day page and recorder settings, and keeps the journal's copy of the voice notes current.
struct JournalBridge: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(DeviceLink.self) private var link
    @Environment(AppSettings.self) private var settings
    @Environment(MoodIconStore.self) private var icons
    @Environment(WallpaperStore.self) private var wallpaper
    @Environment(TranscriptionService.self) private var transcription
    @Query(sort: \Note.createdAt) private var notes: [Note]

    func body(content: Content) -> some View {
        content
            .task { configure() }
            .task(id: signature) { BebeHost.shared.mirror(notes.map(Self.voice)) }
            .onChange(of: status, initial: true) { _, status in BebeHost.shared.recorder = status }
    }

    /// Changes whenever anything the journal shows about a voice note changes.
    private var signature: Int {
        var hasher = Hasher()
        for note in notes {
            hasher.combine(note.id)
            hasher.combine(note.updatedAt)
            hasher.combine(note.transcriptionRaw)
            hasher.combine(note.durationSeconds)
            hasher.combine(note.title)
            hasher.combine(note.body.count)
            hasher.combine(note.errorMessage)
        }
        return hasher.finalize()
    }

    private var status: RecorderStatus {
        RecorderStatus(connected: link.isConnected, battery: link.battery, recording: link.isRecording)
    }

    private static func voice(_ note: Note) -> VoiceNote {
        let state: VoiceNote.State = switch note.transcription {
        case .recording: .recording
        case .queued, .uploading, .transcribing: .pending
        case .failed: .failed
        case .none, .done: .done
        }
        return VoiceNote(
            id: note.id.uuidString, date: note.dayKey, created: note.createdAt, title: note.title, body: note.body,
            duration: note.durationSeconds, audio: note.audioFileName, state: state,
            status: state == .done ? "" : note.preview, fromDevice: note.fromDevice
        )
    }

    private func configure() {
        let host = BebeHost.shared
        let container = context.container
        let settings = settings, icons = icons, wallpaper = wallpaper, link = link, transcription = transcription

        func hosted(_ view: some View) -> AnyView {
            AnyView(
                view
                    .environment(settings)
                    .environment(icons)
                    .environment(wallpaper)
                    .environment(link)
                    .environment(transcription)
                    .modelContainer(container)
            )
        }

        host.voiceEditor = { id in
            guard let uuid = UUID(uuidString: id) else { return nil }
            var descriptor = FetchDescriptor<Note>(predicate: #Predicate { $0.id == uuid })
            descriptor.fetchLimit = 1
            guard let note = try? container.mainContext.fetch(descriptor).first else { return nil }
            // The journal counts 1 as the best mood; the editor's icons count 5 as the best.
            let logged = host.mood(on: note.dayKey)
            let mood = logged == 0 ? 0 : 6 - logged
            return hosted(NoteEditorView(note: note, mood: mood))
        }
        host.newVoiceNote = {
            let note = Note()
            container.mainContext.insert(note)
            try? container.mainContext.save()
            return note.id.uuidString
        }
        host.dayPage = { dayKey in
            hosted(DayCanvasView(dayKey: dayKey))
        }
        host.recorderSettings = {
            hosted(RecorderSettings())
        }
        host.transcribe = { wav in
            try await QuickTranscription.run(wav: wav, settings: settings)
        }
        importOldMoods()
    }

    /// Moods used to be kept per day by the recorder half of the app. They now live in the journal,
    /// so days that only have an old mood are carried over once.
    private func importOldMoods() {
        let key = "importedDayMoods"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let moods = (try? context.fetch(FetchDescriptor<DayMood>())) ?? []
        for entry in moods where (1...5).contains(entry.mood) {
            // Old moods ran from 1 (worst) to 5 (best); the journal runs the other way.
            BebeHost.shared.importMood(date: entry.dayKey, mood: 6 - entry.mood)
        }
        UserDefaults.standard.set(true, forKey: key)
    }
}
