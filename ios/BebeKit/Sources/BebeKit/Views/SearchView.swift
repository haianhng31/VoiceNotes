import SwiftUI

/// Search by words (and, once the model is ready, by meaning), with mood, activity and date filters.
struct SearchView: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var search: SearchModel
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var filter = SearchFilter()
    @State private var results = SearchResults()
    @State private var editing: EditTarget?
    @State private var recent = RecentSearches.load()
    @FocusState private var focused: Bool

    private static let examples = ["rainy day at home", "time with friends", "proud of my work", "could not sleep"]

    var body: some View {
        VStack(spacing: 10) {
            filters
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ModelStatusView()
                    if query.trimmingCharacters(in: .whitespaces).isEmpty && filter.isEmpty {
                        suggestions
                    } else if results.isEmpty {
                        EmptyNote(symbol: "magnifyingglass", title: "No days found", detail: "Try other words or loosen the filters.")
                    } else {
                        section("Matches", results.matches)
                        section("Similar days", results.similar)
                    }
                }
                .padding(.horizontal, Metrics.side)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.top, 8)
        .background(Palette.window.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { bar }
        .onAppear { focused = true }
        .task { await search.prepare() }
        .task(id: SearchKey(query: query, filter: filter, revision: store.revision, ready: search.state == .ready)) {
            // Words first, at once; meaning follows a moment after typing pauses, as in River.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            results = SearchEngine.searchText(query, filter: filter, in: store)
            guard search.state == .ready else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let meaning = await search.meaning(query, filter: filter)
            guard !Task.isCancelled else { return }
            results = SearchEngine.search(query, filter: filter, meaning: meaning, in: store)
        }
        .sheet(item: $editing) { target in
            EntryView(date: target.date)
                .environmentObject(store)
                .page()
        }
    }

    // MARK: Results

    @ViewBuilder
    private func section(_ title: String, _ entries: [DayEntry]) -> some View {
        if !entries.isEmpty {
            Text(title).sectionLabel().padding(.horizontal, 2).padding(.top, 4)
            ForEach(entries) { entry in
                DayCard(entry: entry, title: HighlightsView.title(entry.date)) {
                    remember()
                    editing = EditTarget(date: entry.date)
                }
            }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !recent.isEmpty {
                Text("Recent").sectionLabel().padding(.horizontal, 2)
                chips(recent)
            }
            Text("Try describing a day").sectionLabel().padding(.horizontal, 2)
            chips(Self.examples)
        }
        .padding(.top, 4)
    }

    private func chips(_ items: [String]) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.self) { item in
                Button(item) { query = item }
                    .buttonStyle(TabChipStyle(isOn: true))
            }
        }
    }

    // MARK: Filters

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                Button("All") { filter = SearchFilter() }
                    .buttonStyle(TabChipStyle(isOn: filter.isEmpty))
                Menu {
                    Button("Any mood") { filter.mood = nil }
                    ForEach(Mood.allCases) { mood in
                        Button(mood.label) { filter.mood = mood }
                    }
                } label: {
                    FilterChip(title: filter.mood?.label ?? "Mood", isOn: filter.mood != nil)
                }
                Menu {
                    Button("Any activity") { filter.activity = nil }
                    ForEach(store.activities()) { activity in
                        Button {
                            filter.activity = activity
                        } label: {
                            Label(activity.name, systemImage: activity.icon)
                        }
                    }
                } label: {
                    FilterChip(title: filter.activity?.name ?? "Activity", isOn: filter.activity != nil)
                }
                Menu {
                    ForEach(DateRange.allCases) { range in
                        Button(range.rawValue) { filter.range = range }
                    }
                } label: {
                    FilterChip(title: filter.range == .all ? "Dates" : filter.range.rawValue, isOn: filter.range != .all)
                }
            }
            .padding(.horizontal, Metrics.side)
        }
    }

    // MARK: Search bar

    private var bar: some View {
        HStack(spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.gray)
                TextField("Search your days", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit(remember)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.gray)
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, query.isEmpty ? 14 : 2)
            .frame(height: 52)
            .floating()

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.body)
                    .padding(.horizontal, 14)
                    .frame(height: 52)
                    .floating()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metrics.side)
        .padding(.bottom, 8)
    }

    private func remember() {
        recent = RecentSearches.add(query)
    }
}

private struct SearchKey: Equatable {
    let query: String
    let filter: SearchFilter
    let revision: Int
    let ready: Bool
}

/// Progress of the search model, shown until search by meaning is ready. Mirrors River's ModelStatus.
struct ModelStatusView: View {
    @EnvironmentObject private var search: SearchModel

    var body: some View {
        switch search.state {
        case .ready:
            EmptyView()
        case .idle, .loading:
            status { ProgressView("Preparing search by meaning").progressViewStyle(.linear) }
        case .downloading(let fraction):
            status {
                ProgressView("Downloading the search model, \(Int(fraction * 100))% of 253 MB", value: fraction)
            }
        case .failed(let reason):
            status {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Search by meaning is unavailable").font(.system(size: 14, weight: .semibold))
                    Text(reason).font(.system(size: 13)).foregroundStyle(Palette.gray)
                    Button("Try Again") { Task { await search.prepare() } }
                        .buttonStyle(TabChipStyle(isOn: true))
                }
            }
        }
    }

    private func status<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.system(size: 13))
            .tint(Palette.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 12)
    }
}

private struct FilterChip: View {
    let title: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(isOn ? Palette.ink : Palette.gray)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: Metrics.control)
        .background(isOn ? Palette.chip : .clear, in: RoundedRectangle(cornerRadius: Metrics.controlCorner, style: .continuous))
    }
}

/// The last few queries the user acted on, kept in UserDefaults.
enum RecentSearches {
    private static let key = "recentSearches"

    static func load() -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func add(_ query: String) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return load() }
        var items = load().filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        items.insert(trimmed, at: 0)
        items = Array(items.prefix(6))
        UserDefaults.standard.set(items, forKey: key)
        return items
    }
}
