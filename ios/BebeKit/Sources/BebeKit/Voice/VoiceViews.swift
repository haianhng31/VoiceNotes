import AVFoundation
import SwiftUI

struct VoiceTarget: Identifiable {
    let id: String
}

/// Plays one recording at a time.
@MainActor
final class VoicePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = VoicePlayer()

    @Published private(set) var playing: String?
    private var player: AVAudioPlayer?

    func toggle(_ note: VoiceNote) {
        if playing == note.id {
            stop()
            return
        }
        stop()
        guard let audio = note.audio, VoiceAudio.exists(audio) else { return }
        do {
            #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            let player = try AVAudioPlayer(contentsOf: VoiceAudio.url(audio))
            player.delegate = self
            player.play()
            self.player = player
            playing = note.id
        } catch {
            print("could not play \(audio): \(error)")
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}

enum VoiceFormat {
    static func time(_ note: VoiceNote) -> String {
        var text = note.created.formatted(date: .omitted, time: .shortened)
        if let duration = note.duration, duration >= 1 {
            let seconds = Int(duration.rounded())
            text += " · " + String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        return text
    }

    /// "Today", "Yesterday", or "Monday, Dec 21".
    static func day(_ key: String) -> String {
        if key == DayKey.today { return "Today" }
        if let yesterday = DayKey.calendar.date(byAdding: .day, value: -1, to: Date()), key == DayKey.key(yesterday) {
            return "Yesterday"
        }
        return DayKey.long(key)
    }
}

/// One voice note: play button, title, time, and the transcript or what it is waiting for.
struct VoiceRow: View {
    let note: VoiceNote
    var compact = false
    let onOpen: () -> Void
    @ObservedObject private var player = VoicePlayer.shared

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                player.toggle(note)
            } label: {
                Image(systemName: player.playing == note.id ? "stop.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(canPlay ? Palette.playInk : Color.white)
                    .frame(width: 36, height: 36)
                    .background(canPlay ? Palette.play : Palette.gray.opacity(0.45), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .accessibilityLabel(player.playing == note.id ? "Stop" : "Play \(note.displayTitle)")

            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(note.displayTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(VoiceFormat.time(note))
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.gray)
                            .fixedSize()
                    }
                    detail
                    if !compact {
                        HStack(spacing: 3) {
                            Image(systemName: note.fromDevice ? "rectangle.portrait" : "mic").font(.system(size: 10, weight: .medium))
                            Text(note.fromDevice ? "Recorder" : "Microphone").font(.system(size: 12))
                        }
                        .foregroundStyle(Palette.gray)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    private var canPlay: Bool {
        note.state != .recording && VoiceAudio.exists(note.audio)
    }

    @ViewBuilder
    private var detail: some View {
        switch note.state {
        case .done:
            if !note.body.isEmpty {
                Text(note.body)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.body)
                    .lineSpacing(2)
                    .lineLimit(compact ? 1 : 2)
                    .multilineTextAlignment(.leading)
            }
        case .recording, .pending:
            HStack(spacing: 6) {
                Circle().fill(Palette.star).frame(width: 6, height: 6)
                Text(note.status.isEmpty ? "Waiting" : note.status).font(.system(size: 13)).foregroundStyle(Palette.gray)
            }
        case .failed:
            Text(note.status.isEmpty ? "Transcription failed" : note.status)
                .font(.system(size: 13))
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }
}

/// Rows in one card, separated by hairlines.
struct VoiceCard: View {
    let notes: [VoiceNote]
    var compact = false
    let onOpen: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                if index > 0 {
                    Divider().overlay(Palette.line)
                }
                VoiceRow(note: note, compact: compact) { onOpen(note.id) }
            }
        }
    }
}

/// The Voice tab: every voice note, newest day first.
struct VoiceView: View {
    @EnvironmentObject private var store: JournalStore
    let onOpen: (String) -> Void

    var body: some View {
        let notes = store.voiceNotes()
        if notes.isEmpty {
            EmptyNote(
                symbol: "waveform", title: "No voice notes yet",
                detail: "Hold the button on your recorder, or tap the microphone, and they will appear here."
            )
        } else {
            let groups = Dictionary(grouping: notes, by: \.date).sorted { $0.key > $1.key }
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(groups, id: \.key) { date, dayNotes in
                    Text(VoiceFormat.day(date)).sectionLabel().padding(.horizontal, 4).padding(.top, 2)
                    VoiceCard(notes: dayNotes.sorted { $0.created < $1.created }, onOpen: onOpen)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 2)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
                        .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
                }
            }
        }
    }
}

/// A voice note the app does not own on this device (it came from iCloud): read and play only.
struct VoiceDetail: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var player = VoicePlayer.shared
    let id: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Voice note").font(.system(size: 22, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, Metrics.side)
            .padding(.vertical, 12)
            ScrollView {
                if let note = store.voiceNote(id) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(note.displayTitle).font(.system(size: 18, weight: .semibold))
                        Text("\(DayKey.long(note.date)) · \(VoiceFormat.time(note))")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.gray)
                        if VoiceAudio.exists(note.audio) {
                            Button {
                                player.toggle(note)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: player.playing == note.id ? "stop.fill" : "play.fill")
                                    Text(player.playing == note.id ? "Stop" : "Play recording")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                        if !note.body.isEmpty {
                            Text(note.body)
                                .font(.system(size: 16))
                                .foregroundStyle(Palette.body)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                        } else if note.state != .done {
                            Text(note.status).font(.system(size: 14)).foregroundStyle(Palette.gray)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    .padding(.horizontal, Metrics.side)
                } else {
                    EmptyNote(symbol: "waveform", title: "This voice note is gone", detail: "It was deleted on the device that recorded it.")
                        .padding(.horizontal, Metrics.side)
                }
            }
        }
        .background(Palette.window.ignoresSafeArea())
        .onDisappear { player.stop() }
    }
}
