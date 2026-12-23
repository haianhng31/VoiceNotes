import SwiftUI

struct EditTarget: Identifiable {
    let date: String
    var id: String { date }
}

enum HomeTab: String, CaseIterable, Identifiable {
    case month = "Month"
    case days = "Days"
    case voice = "Voice"
    case highlights = "Highlights"
    case habits = "Habits"

    var id: String { rawValue }
}

/// The journal's whole interface. The app around it plugs its recorder screens in through `BebeHost`.
public struct BebeRootView: View {
    public init() {}

    public var body: some View {
        RootView()
            .preferredColorScheme(.light)
    }
}

struct RootView: View {
    @ObservedObject private var host = BebeHost.shared
    @State private var openVoice: VoiceTarget?
    @StateObject private var store: JournalStore
    @StateObject private var search: SearchModel
    @StateObject private var sync: CloudSync
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = HomeTab.month
    @State private var month = DayKey.startOfMonth(Date())
    @State private var editing: EditTarget?
    @State private var showingSettings = false
    @State private var showingSearch = false

    init() {
        let store = JournalStore.shared
        _store = StateObject(wrappedValue: store)
        _search = StateObject(wrappedValue: SearchModel(store: store))
        _sync = StateObject(wrappedValue: CloudSync(store: store))
    }

    var body: some View {
        layout
        .background(Palette.window.ignoresSafeArea())
        .sheet(item: $editing) { target in
            EntryView(date: target.date)
                .environmentObject(store)
                .page()
        }
        .cover(isPresented: $showingSearch) {
            SearchView()
                .environmentObject(store)
                .environmentObject(search)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
                .page()
                .environmentObject(store)
                .environmentObject(search)
                .environmentObject(sync)
        }
        .sheet(item: $openVoice) { target in
            if let editor = host.voiceEditor?(target.id) {
                editor
            } else {
                VoiceDetail(id: target.id)
                    .environmentObject(store)
                    .page()
            }
        }
        .environmentObject(store)
        .environmentObject(sync)
        .task { sync.start() }
        .task { await search.prepareIfInstalled() }
        .onChange(of: store.revision) { search.reindex() }
        .onChange(of: scenePhase) {
            if scenePhase == .background {
                Task { await search.enteredBackground() }
            } else if scenePhase == .active {
                Task { await sync.refresh() }
            }
        }
    }

    @ViewBuilder
    private var layout: some View {
        #if os(macOS)
        MacHome(
            tab: $tab, month: $month, onOpen: open, onVoice: { openVoice = VoiceTarget(id: $0) },
            onSearch: { showingSearch = true }, onSettings: { showingSettings = true }
        )
        #else
        VStack(spacing: 12) {
            header
            tabs
            ScrollView {
                Group {
                    switch tab {
                    case .month: MonthView(month: month, previewsOnTap: true, onPick: open, onVoice: { openVoice = VoiceTarget(id: $0) })
                    case .days: DaysView(month: month, onPick: open)
                    case .voice: VoiceView { openVoice = VoiceTarget(id: $0) }
                    case .highlights: HighlightsView(onPick: open)
                    case .habits: HabitsView()
                    }
                }
                .padding(.horizontal, Metrics.side)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, minHeight: 420, alignment: .top)
                .contentShape(Rectangle())
            }
            // On Month and Days, a sideways swipe turns the page: left for the next month, right for the one before.
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { drag in
                    guard tab == .month || tab == .days else { return }
                    let across = drag.translation.width, down = drag.translation.height
                    guard abs(across) > 60, abs(across) > abs(down) * 2 else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        month = DayKey.month(month, offsetBy: across < 0 ? 1 : -1)
                    }
                }
            )
        }
        .padding(.top, 8)
        .safeAreaInset(edge: .bottom) { dock }
        #endif
    }

    private func open(_ date: String) {
        editing = EditTarget(date: date)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Group {
                if tab != .month && tab != .days {
                    Text(tab.rawValue).fontWeight(.semibold)
                } else {
                    Text(month.formatted(.dateTime.month(.wide))).fontWeight(.semibold)
                        + Text(" " + month.formatted(.dateTime.year())).foregroundColor(Palette.gray)
                }
            }
            .font(.system(size: 22))
            Spacer()
            if (tab == .month || tab == .days) && month != DayKey.startOfMonth(Date()) {
                // Sits with the recorder chip and Settings, and only while another month is showing.
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { month = DayKey.startOfMonth(Date()) }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 36, height: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to today")
            }
            if let recorder = host.recorder {
                Button {
                    showingSettings = true
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(recorder.connected ? Color(hex: 0x2E9E5B) : Palette.gray.opacity(0.5)).frame(width: 7, height: 7)
                        Image(systemName: recorder.recording ? "waveform" : "rectangle.portrait")
                            .font(.system(size: 12, weight: .medium))
                        if recorder.connected, let battery = recorder.battery {
                            Text("\(battery)%").font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .foregroundStyle(Palette.body)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Palette.card, in: Capsule())
                    .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recorder.connected ? "Recorder connected" : "Recorder not connected")
            }
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(IconChipStyle())
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, Metrics.side)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(HomeTab.allCases) { option in
                        Button(option.rawValue) { tab = option }
                            .buttonStyle(TabChipStyle(isOn: tab == option, inset: 9, selects: true))
                            .accessibilityAddTraits(tab == option ? .isSelected : [])
                    }
                }
            }
            Spacer(minLength: 0)
            if tab == .month || tab == .days {
                Button {
                    month = DayKey.month(month, offsetBy: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(IconChipStyle(filled: false, width: 34))
                .accessibilityLabel("Previous month")
                Button {
                    month = DayKey.month(month, offsetBy: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(IconChipStyle(filled: false, width: 34))
                .accessibilityLabel("Next month")
            }
        }
        .padding(.horizontal, Metrics.side)
    }

    private var dock: some View {
        HStack(spacing: 9) {
            Button {
                showingSearch = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
                    Text("Search your days").font(.system(size: 16))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Palette.gray)
                .padding(.horizontal, 14)
                .frame(height: 52)
                .floating()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search your days")
            if host.newVoiceNote != nil {
                Button {
                    if let id = host.newVoiceNote?() {
                        openVoice = VoiceTarget(id: id)
                    }
                } label: {
                    Image(systemName: "mic")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Palette.recordInk)
                        .frame(width: 52, height: 52)
                        .background(Palette.record, in: RoundedRectangle(cornerRadius: Metrics.barCorner, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Record a voice note")
            }
            Button {
                open(DayKey.today)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Palette.body)
                    .frame(width: 52, height: 52)
                    .floating()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log today")
        }
        .padding(.horizontal, Metrics.side)
        .padding(.bottom, 8)
    }
}

