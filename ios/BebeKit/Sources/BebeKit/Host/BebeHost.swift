import SwiftUI

/// A voice note as the journal keeps it. The app records and transcribes; the journal stores a copy
/// so voice notes show up next to the day, in search, and on the user's other devices.
public struct VoiceNote: Identifiable, Equatable, Sendable {
    public enum State: Int, Sendable {
        case done = 0
        case recording
        case pending
        case failed
    }

    public var id: String
    /// Day key, "yyyy-MM-dd".
    public var date: String
    public var created: Date
    public var title: String
    public var body: String
    public var duration: Double?
    /// File name inside the shared audio folder, when the recording is kept.
    public var audio: String?
    public var state: State
    /// What to show while the note is not done, for example "Transcribing".
    public var status: String
    public var fromDevice: Bool

    public init(
        id: String, date: String, created: Date, title: String, body: String, duration: Double?, audio: String?,
        state: State, status: String, fromDevice: Bool
    ) {
        self.id = id
        self.date = date
        self.created = created
        self.title = title
        self.body = body
        self.duration = duration
        self.audio = audio
        self.state = state
        self.status = status
        self.fromDevice = fromDevice
    }

    var displayTitle: String {
        if !title.isEmpty { return title }
        return state == .recording ? "Recording" : "Voice note"
    }
}

public struct RecorderStatus: Equatable, Sendable {
    public var connected: Bool
    public var battery: Int?
    public var recording: Bool

    public init(connected: Bool, battery: Int?, recording: Bool) {
        self.connected = connected
        self.battery = battery
        self.recording = recording
    }
}

/// The seam between the journal and the app around it. The iPhone app fills this in with its recorder,
/// transcription and day-page screens; on the Mac it stays empty and those entry points are hidden.
@MainActor
public final class BebeHost: ObservableObject {
    public static let shared = BebeHost()

    /// The recorder's state, or nil when the app has no recorder support.
    @Published public var recorder: RecorderStatus?

    /// The app's editor for a voice note it owns; nil when the note only exists in the journal.
    public var voiceEditor: ((String) -> AnyView?)?
    /// Creates an empty voice note and returns its id, ready to be opened in the editor.
    public var newVoiceNote: (() -> String?)?
    /// The scrapbook page of a day.
    public var dayPage: ((String) -> AnyView)?
    /// The app's own sections for the Settings screen: recorder, wallpaper and transcription.
    public var recorderSettings: (() -> AnyView)?
    /// Turns a recording into text with the app's transcription settings; nil means the journal uses its own.
    public var transcribe: ((URL) async throws -> String)?

    private init() {}

    /// Replaces the journal's copy of this device's voice notes with the app's current list.
    public func mirror(_ notes: [VoiceNote]) {
        JournalStore.shared.mirrorVoice(notes)
    }

    /// The mood logged for a day, 1 (great) to 5 (rough), or 0 when the day has no entry.
    public func mood(on date: String) -> Int {
        JournalStore.shared.entry(on: date)?.mood.rawValue ?? 0
    }

    /// Brings a mood from the app's older day-mood record into the journal, unless the day already has an entry.
    public func importMood(date: String, mood: Int) {
        let store = JournalStore.shared
        guard store.entry(on: date) == nil, let mood = Mood(rawValue: mood) else { return }
        store.save(date: date, mood: mood, note: "", activityIDs: [], highlighted: false)
    }
}

/// Where recordings live: the same folder the recorder writes to, so both halves see the same files.
enum VoiceAudio {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func url(_ filename: String) -> URL {
        directory.appendingPathComponent(filename)
    }

    static func exists(_ filename: String?) -> Bool {
        guard let filename, !filename.contains("/") else { return false }
        return FileManager.default.fileExists(atPath: url(filename).path)
    }
}
