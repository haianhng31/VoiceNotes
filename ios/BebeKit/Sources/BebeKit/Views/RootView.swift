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

/// The journal's whole interface. The app passes in its voice notes screen, which becomes the Voice tab.
public struct BebeRootView: View {
    private let voice: AnyView?

    public init(voice: AnyView? = nil) {
        self.voice = voice
    }

    public var body: some View {
        RootView(voice: voice)
            .preferredColorScheme(.light)
    }
}

struct RootView: View {
    let voice: AnyView?
    @StateObject private var store: JournalStore
    @StateObject private var search: SearchModel
    @StateObject private var sync: CloudSync
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = HomeTab.month
    @State private var month = DayKey.startOfMonth(Date())
    @State private var editing: EditTarget?
    @State private var showingSettings = false
    @State private var showingSearch = false

    init(voice: AnyView? = nil) {
        self.voice = voice
        let store = JournalStore()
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
            tab: $tab, month: $month, tabs: tabOptions, voice: voice, onOpen: open,
            onSearch: { showingSearch = true }, onSettings: { showingSettings = true }
        )
        #else
        VStack(spacing: 12) {
            header
            tabs
            if tab == .voice, let voice {
                voice
            } else {
                ScrollView {
                    Group {
                        switch tab {
                        case .month: MonthView(month: month, onPick: open)
                        case .days: DaysView(month: month, onPick: open)
                        case .highlights: HighlightsView(onPick: open)
                        case .habits: HabitsView()
                        case .voice: EmptyView()
                        }
                    }
                    .padding(.horizontal, Metrics.side)
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.top, 8)
        .safeAreaInset(edge: .bottom) { dock }
        #endif
    }

    /// Voice appears only when the app supplied a voice notes screen.
    private var tabOptions: [HomeTab] {
        HomeTab.allCases.filter { $0 != .voice || voice != nil }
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
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "person")
            }
            .buttonStyle(IconChipStyle())
            .accessibilityLabel("Settings and account")
        }
        .padding(.horizontal, Metrics.side)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(tabOptions) { option in
                        Button(option.rawValue) { tab = option }
                            .buttonStyle(TabChipStyle(isOn: tab == option, inset: 9))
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

