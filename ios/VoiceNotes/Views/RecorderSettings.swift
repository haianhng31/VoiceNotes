import BebeKit
import SwiftUI

/// The recorder's part of Settings: pairing, wallpaper, mood icons and transcription.
/// The journal shows these sections inline on its own Settings screen.
struct RecorderSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(DeviceLink.self) private var link
    @Environment(MoodIconStore.self) private var icons
    @Environment(WallpaperStore.self) private var wallpaper
    @State private var newTerm = ""
    @State private var newHint = ""
    @State private var editingWallpaper = false
    @State private var editingMood: EditedMood?

    private struct EditedMood: Identifiable {
        let mood: Int
        var id: Int { mood }
    }

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 12) {
            SettingsSection(title: "Recorder") {
                recorder
            }
            SettingsSection(title: "Recorder wallpaper") {
                wallpaperEditor
            }
            SettingsSection(title: "Transcription") {
                SecureField("Soniox API key", text: $settings.apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .neoField()
                footer("Voice notes and dictated notes are sent to Soniox to be turned into text (\(SonioxClient.model)). The key stays in this iPhone's keychain.")
            }
            SettingsSection(title: "Languages you speak") {
                languageEditor
            }
            SettingsSection(title: "Names and terms") {
                vocabularyEditor
            }
            SettingsSection(title: "Voice note mood icons") {
                ForEach(1...MoodIcons.count, id: \.self) { mood in
                    iconRow(mood)
                }
                if icons.hasOverrides {
                    Button("Reset all to defaults") {
                        icons.resetAll()
                    }
                    .buttonStyle(NeoButtonStyle())
                }
            }
        }
        .sheet(isPresented: $editingWallpaper) {
            WallpaperEditorView()
                .environment(wallpaper)
                .environment(link)
        }
        .sheet(item: $editingMood) { edited in
            MoodIconEditorView(mood: edited.mood)
                .environment(icons)
        }
    }

    private var recorder: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                NeoTag(text: link.isConnected ? "Connected" : "Not connected", fill: link.isConnected ? Neo.green : Neo.chip)
                if let battery = link.battery {
                    NeoTag(text: "\(battery)%")
                }
                if let firmware = link.firmware {
                    NeoTag(text: "FW \(firmware)")
                }
            }
            if let lastHelloAt = link.lastHelloAt {
                footer("Last sync \(lastHelloAt.formatted(date: .abbreviated, time: .shortened))")
            }
            HStack(spacing: 6) {
                Button("Pair recorder") {
                    Task { await link.pair() }
                }
                .buttonStyle(NeoButtonStyle())
                Button("Unpair") {
                    Task { await link.unpair() }
                }
                .buttonStyle(NeoButtonStyle())
            }
            Button {
                link.resetDevice()
            } label: {
                HStack {
                    Text("Reset recorder from phone")
                    if link.pendingReset {
                        NeoTag(text: "Pending", fill: Neo.yellow)
                    }
                }
            }
            .buttonStyle(NeoButtonStyle())
            footer("Overwrites the recorder with the phone's clock and the current wallpaper. Normally everything syncs on its own whenever the recorder connects.")
            if let error = link.lastError {
                Text(error)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.red)
            }
        }
    }

    private var wallpaperEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Group {
                    if let image = wallpaper.image {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .foregroundStyle(Neo.ink)
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(Neo.muted)
                    }
                }
                .frame(width: 84, height: 84)
                .padding(4)
                .neoChip(Neo.paper)
                VStack(alignment: .leading, spacing: 6) {
                    Button(wallpaper.bitmap == nil ? "Choose photo" : "Change") {
                        editingWallpaper = true
                    }
                    .buttonStyle(NeoButtonStyle())
                    if wallpaper.bitmap != nil {
                        Button("Remove") {
                            wallpaper.set(nil)
                            link.wallpaperChanged()
                        }
                        .buttonStyle(NeoButtonStyle())
                    }
                }
                Spacer()
            }
            footer(wallpaper.bitmap == nil
                ? "The recorder shows a \(WallpaperStore.size) by \(WallpaperStore.size) image on its home screen. Pick a photo to convert it."
                : (link.wallpaperInSync ? "The recorder has the current wallpaper." : "The wallpaper will be sent the next time the recorder connects."))
        }
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Neo.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var languageSuggestions: [LanguageHint] {
        LanguageHints.matches(newHint, excluding: settings.languageHintList)
    }

    private var canAddHint: Bool {
        guard let code = LanguageHints.resolve(newHint) else { return false }
        return !settings.languageHintList.contains(code)
    }

    private var languageEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField("Add a language", text: $newHint)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .neoField()
                    .onSubmit(addHint)
                Button("Add", action: addHint)
                    .buttonStyle(NeoButtonStyle())
                    .disabled(!canAddHint)
                    .opacity(canAddHint ? 1 : 0.5)
            }
            if !languageSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(languageSuggestions.prefix(8))) { language in
                        Button {
                            settings.addLanguage(language.code)
                            newHint = ""
                        } label: {
                            HStack {
                                Text(language.localizedName)
                                    .font(.system(size: 15))
                                Spacer()
                                Text(language.code)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Neo.muted)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Neo.ink)
                        .accessibilityLabel("\(language.localizedName), \(language.code)")
                    }
                }
                .background(Neo.paper, in: RoundedRectangle(cornerRadius: Neo.buttonRadius, style: .continuous))
            }
            chips(settings.languageHintList, label: LanguageHints.displayName(for:), remove: settings.removeLanguage)
            footer(settings.languageHintList.isEmpty
                ? "Languages added here are sent as hints so speech is recognized in those languages."
                : "\(settings.languageHintList.count) language\(settings.languageHintList.count == 1 ? "" : "s") sent as hints with every transcription.")
        }
    }

    private var vocabularyEditor: some View {
        let blank = newTerm.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField("Add a name or term", text: $newTerm)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .neoField()
                    .onSubmit(addTerm)
                Button("Add", action: addTerm)
                    .buttonStyle(NeoButtonStyle())
                    .disabled(blank)
                    .opacity(blank ? 0.5 : 1)
            }
            chips(settings.vocabularyTerms, label: { $0 }, remove: settings.removeTerm)
            footer(settings.vocabularyTerms.isEmpty
                ? "Names and jargon added here are sent as context so they are recognized."
                : "\(settings.vocabularyTerms.count) term\(settings.vocabularyTerms.count == 1 ? "" : "s") sent as context with every transcription.")
        }
    }

    @ViewBuilder
    private func chips(_ tokens: [String], label: @escaping (String) -> String, remove: @escaping (String) -> Void) -> some View {
        if !tokens.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(tokens, id: \.self) { token in
                    HStack(spacing: 4) {
                        Text(label(token))
                            .font(.system(size: 14, weight: .medium))
                            .lineLimit(1)
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) {
                                remove(token)
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Neo.muted)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(label(token))")
                    }
                    .foregroundStyle(Neo.ink)
                    .padding(.leading, 10)
                    .padding(.trailing, 2)
                    .frame(minHeight: 32)
                    .neoChip(Neo.chip)
                }
            }
        }
    }

    private func addTerm() {
        settings.addTerm(newTerm)
        newTerm = ""
    }

    private func addHint() {
        guard canAddHint else { return }
        settings.addLanguage(newHint)
        newHint = ""
    }

    private func iconRow(_ mood: Int) -> some View {
        HStack(spacing: 12) {
            MoodGlyph(mood: mood, size: 32)
                .padding(4)
                .neoChip(Neo.paper)
            VStack(alignment: .leading, spacing: 1) {
                Text("Mood \(mood)")
                    .font(.system(size: 15))
                    .foregroundStyle(Neo.ink)
                Text(icons.isCustom(mood) ? "Custom" : "Default")
                    .font(.system(size: 13))
                    .foregroundStyle(Neo.muted)
            }
            Spacer()
            Button("Edit") {
                editingMood = EditedMood(mood: mood)
            }
            .buttonStyle(NeoButtonStyle())
            if icons.isCustom(mood) {
                Button {
                    icons.setOverride(nil, for: mood)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(NeoIconButtonStyle(fill: Neo.chip, size: 40))
                .accessibilityLabel("Reset mood \(mood) icon")
            }
        }
    }
}
