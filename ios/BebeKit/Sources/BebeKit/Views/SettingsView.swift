import SwiftUI
import UniformTypeIdentifiers

/// Settings and account. Sections are added as features land.
struct SettingsView: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var search: SearchModel
    @EnvironmentObject private var sync: CloudSync
    @Environment(\.dismiss) private var dismiss
    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 21 * 60
    @State private var reminderDenied = false
    @State private var editingActivities = false
    @State private var editingHabits = false
    @State private var showingRecorder = false
    @State private var sonioxKey = Keychain.get(Keychain.sonioxAccount)
    @AppStorage("dictationLanguages") private var dictationLanguages = ""
    @AppStorage("lastBackupExport") private var lastExport = 0.0
    @State private var exportDocument: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var backupMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.system(size: 22, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, Metrics.side)
            .padding(.vertical, 12)

            ScrollView {
                VStack(spacing: 12) {
                    SettingsSection(title: "Journal") {
                        SettingsRow(label: "Days logged", value: "\(store.dayCount())")
                        Divider().overlay(Palette.line)
                        SettingsRow(label: "Highlights", value: "\(store.highlightedEntries().count)")
                    }
                    SettingsSection(title: "Daily reminder") {
                        Toggle("Remind me to log my day", isOn: $reminderOn)
                            .font(.system(size: 15))
                            .tint(Palette.ink)
                        if reminderOn {
                            DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                                .font(.system(size: 15))
                        }
                        if reminderDenied {
                            Text("Notifications are turned off for bebe. Allow them in the Settings app to get reminders.")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.gray)
                        }
                    }
                    SettingsSection(title: "Activities") {
                        SettingsRow(label: "In use", value: "\(store.activities().count)")
                        Button("Edit activities") { editingActivities = true }
                            .buttonStyle(TabChipStyle(isOn: true))
                    }
                    SettingsSection(title: "Habits") {
                        SettingsRow(label: "Tracking", value: "\(store.habits().count)")
                        Button("Edit habits") { editingHabits = true }
                            .buttonStyle(TabChipStyle(isOn: true))
                    }
                    SettingsSection(title: "Search by meaning") {
                        let progress = search.progress()
                        SettingsRow(label: "Model", value: modelStatus)
                        Divider().overlay(Palette.line)
                        SettingsRow(label: "Days indexed", value: "\(progress.indexed) of \(progress.total)")
                        if search.state == .idle || isFailed {
                            Button(search.isInstalled ? "Load model" : "Download model (253 MB)") {
                                Task { await search.prepare() }
                            }
                            .buttonStyle(TabChipStyle(isOn: true))
                        }
                    }
                    if BebeHost.shared.recorderSettings != nil {
                        SettingsSection(title: "Recorder and voice notes") {
                            Text("Pair the recorder, choose its wallpaper and mood faces, and set up transcription.")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.gray)
                            Button("Recorder and transcription") { showingRecorder = true }
                                .buttonStyle(TabChipStyle(isOn: true))
                        }
                    } else {
                    SettingsSection(title: "Dictation") {
                        Text("The microphone button on a note records your voice and sends the recording to Soniox to be turned into text. It needs your own Soniox API key, which is kept in this device's keychain.")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.gray)
                        SecureField("Soniox API key", text: $sonioxKey)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15))
                            .padding(.horizontal, 12)
                            .frame(height: Metrics.control)
                            .background(Palette.window, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
                            .onChange(of: sonioxKey) { Keychain.set(sonioxKey, account: Keychain.sonioxAccount) }
                        TextField("Languages you speak, for example en, vi", text: $dictationLanguages)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15))
                            .padding(.horizontal, 12)
                            .frame(height: Metrics.control)
                            .background(Palette.window, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
                    }
                    }
                    SettingsSection(title: "iCloud sync") {
                        Text("Your journal is kept in your private iCloud and stays in step across your iPhone and Mac.")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.gray)
                        SettingsRow(label: "Status", value: sync.status.label)
                        if !sync.detail.isEmpty {
                            Text(sync.detail)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.gray)
                                .textSelection(.enabled)
                        }
                        Button("Sync now") { Task { await sync.refresh() } }
                            .buttonStyle(TabChipStyle(isOn: true))
                    }
                    SettingsSection(title: "Backup") {
                        Text("A backup is one file with every day and photo. Keep it in iCloud Drive or on your computer so the journal survives a lost phone or a deleted app.")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.gray)
                        SettingsRow(
                            label: "Last export",
                            value: lastExport > 0
                                ? Date(timeIntervalSince1970: lastExport).formatted(date: .abbreviated, time: .shortened)
                                : "Never"
                        )
                        HStack(spacing: 6) {
                            Button("Export backup") { startExport() }
                                .buttonStyle(TabChipStyle(isOn: true))
                            Button("Import backup") { importing = true }
                                .buttonStyle(TabChipStyle(isOn: true))
                        }
                        if let backupMessage {
                            Text(backupMessage)
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.body)
                        }
                    }
                    SettingsSection(title: "Privacy") {
                        SettingsRow(label: "Storage", value: "On this iPhone only")
                    }
                    #if DEBUG
                    SettingsSection(title: "Developer") {
                        Button("Add sample days") { SampleData.seed(store) }
                            .buttonStyle(TabChipStyle(isOn: true))
                    }
                    #endif
                }
                .padding(.horizontal, Metrics.side)
                .padding(.bottom, 24)
            }
        }
        .background(Palette.window.ignoresSafeArea())
        .sheet(isPresented: $showingRecorder) {
            if let settings = BebeHost.shared.recorderSettings?() {
                settings
            }
        }
        .sheet(isPresented: $editingHabits) {
            HabitsEditor()
                .environmentObject(store)
                .page()
        }
        .sheet(isPresented: $editingActivities) {
            ActivitiesEditor()
                .environmentObject(store)
                .page()
        }
        .fileExporter(
            isPresented: $exporting, document: exportDocument, contentType: .data,
            defaultFilename: Backup.defaultName() + "." + Backup.fileExtension
        ) { result in
            switch result {
            case .success:
                lastExport = Date().timeIntervalSince1970
                backupMessage = "Backup saved."
            case .failure(let error):
                backupMessage = "Could not save the backup: \(error.localizedDescription)"
            }
            exportDocument = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                do {
                    backupMessage = try Backup.restore(from: url, into: store).message
                } catch {
                    backupMessage = "Could not import: \(error.localizedDescription)"
                }
            case .failure(let error):
                backupMessage = "Could not open the file: \(error.localizedDescription)"
            }
        }
        .onChange(of: reminderOn) { applyReminder() }
        .onChange(of: reminderMinutes) { applyReminder() }
    }
}

extension SettingsView {
    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                reminderMinutes = (parts.hour ?? 21) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func startExport() {
        do {
            exportDocument = BackupDocument(url: try Backup.export(from: store))
            exporting = true
        } catch {
            backupMessage = "Could not create the backup: \(error.localizedDescription)"
        }
    }

    private func applyReminder() {
        guard reminderOn else {
            Reminder.cancel()
            return
        }
        Task {
            let allowed = await Reminder.schedule(hour: reminderMinutes / 60, minute: reminderMinutes % 60)
            reminderDenied = !allowed
            if !allowed {
                reminderOn = false
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = search.state { return true }
        return false
    }

    private var modelStatus: String {
        switch search.state {
        case .idle: search.isInstalled ? "Installed" : "Not downloaded"
        case .downloading(let fraction): "Downloading \(Int(fraction * 100))%"
        case .loading: "Preparing"
        case .ready: "Ready"
        case .failed: "Failed"
        }
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).sectionLabel()
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct SettingsRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).font(.system(size: 15))
            Spacer()
            Text(value).font(.system(size: 15)).foregroundStyle(Palette.gray)
        }
        .frame(minHeight: 28)
    }
}
