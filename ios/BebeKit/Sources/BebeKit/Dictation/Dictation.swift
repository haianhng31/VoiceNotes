import AVFoundation
import SwiftUI

/// Records speech, sends it to Soniox, and hands back the text.
@MainActor
final class Dictation: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case recording(since: Date)
        case transcribing
        case failed(String)
    }

    @Published private(set) var state = State.idle
    private var recorder: AVAudioRecorder?
    private var file: URL?

    static var languageHints: [String] {
        (UserDefaults.standard.string(forKey: "dictationLanguages") ?? "")
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { $0.lowercased() }
    }

    var isBusy: Bool {
        switch state {
        case .recording, .transcribing: true
        case .idle, .failed: false
        }
    }

    func start() async {
        guard !isBusy else { return }
        guard BebeHost.shared.transcribe != nil || !Keychain.get(Keychain.sonioxAccount).isEmpty else {
            state = .failed(SonioxError.missingAPIKey.localizedDescription)
            return
        }
        guard await Self.allowed() else {
            state = .failed("Allow microphone access for this app in Settings")
            return
        }
        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            #endif
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString).wav")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            guard recorder.record() else {
                state = .failed("Could not start recording")
                return
            }
            self.recorder = recorder
            file = url
            state = .recording(since: Date())
        } catch {
            state = .failed("Could not start recording: \(error.localizedDescription)")
        }
    }

    /// Stops recording and returns the transcript, or nil when it failed (see `state`).
    func finish() async -> String? {
        guard case .recording = state, let recorder, let file else { return nil }
        recorder.stop()
        self.recorder = nil
        self.file = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        state = .transcribing
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            let text: String
            if let transcribe = BebeHost.shared.transcribe {
                // On the phone the app transcribes, with the same key, languages and vocabulary as voice notes.
                text = try await transcribe(file)
            } else {
                let client = SonioxClient(apiKey: Keychain.get(Keychain.sonioxAccount))
                text = try await client.transcribe(wav: file, languageHints: Self.languageHints)
            }
            state = .idle
            return text
        } catch {
            state = .failed(error.localizedDescription)
            return nil
        }
    }

    func cancel() {
        recorder?.stop()
        recorder = nil
        if let file {
            try? FileManager.default.removeItem(at: file)
        }
        file = nil
        state = .idle
    }

    private static func allowed() async -> Bool {
        #if os(iOS)
        await AVAudioApplication.requestRecordPermission()
        #else
        await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }
}

/// Microphone button that dictates into a note: tap to start, tap again to stop and insert the text.
struct DictationButton: View {
    @Binding var text: String
    @StateObject private var dictation = Dictation()

    var body: some View {
        HStack(spacing: 8) {
            switch dictation.state {
            case .recording(let since):
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Self.elapsed(from: since, to: context.date))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.red)
                }
            case .transcribing:
                Text("Transcribing").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.gray)
            case .failed(let message):
                Text(message).font(.system(size: 12)).foregroundStyle(.red).lineLimit(2).multilineTextAlignment(.trailing)
            case .idle:
                EmptyView()
            }
            Button {
                Task { await toggle() }
            } label: {
                Group {
                    if dictation.state == .transcribing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: isRecording ? "stop.fill" : "mic")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isRecording ? Color.white : Palette.body)
                    }
                }
                .frame(width: 32, height: 32)
                .background(isRecording ? Color.red : Palette.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(dictation.state == .transcribing)
            .accessibilityLabel(isRecording ? "Stop dictation" : "Dictate the note")
        }
        .onDisappear { dictation.cancel() }
    }

    private var isRecording: Bool {
        if case .recording = dictation.state { return true }
        return false
    }

    private func toggle() async {
        if isRecording {
            guard let spoken = await dictation.finish(), !spoken.isEmpty else { return }
            let existing = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = existing.isEmpty ? spoken : existing + "\n\n" + spoken
        } else {
            await dictation.start()
        }
    }

    private static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
