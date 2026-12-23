import Foundation
import GRDB
import Gemmbeddings

/// Owns the on-device model: download and setup, the background indexer, and meaning lookups.
/// The lifecycle follows River's `prepareModel()`: idle, downloading, loading, ready or failed.
@MainActor
final class SearchModel: ObservableObject {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case loading
        case ready
        case failed(String)
    }

    static let capabilities: [Capability] = [.queries, .documentsUpTo(500)]

    @Published private(set) var state = State.idle
    private(set) var embedder: TextEmbedder?

    private let store: JournalStore
    private let directory: URL
    private var preparing: Task<Void, Never>?
    private var indexing: Task<Void, Never>?
    private var queryCache: [(query: String, vector: [Float])] = []

    init(store: JournalStore) {
        self.store = store
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.temporaryDirectory
        directory = support.appendingPathComponent("model", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The model can be downloaded again, so keep its 253 MB out of iCloud and computer backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = directory
        try? folder.setResourceValues(values)
    }

    var isInstalled: Bool { ModelStore.isReady(Self.capabilities, in: directory) }

    /// Days whose vector is current, and all days.
    func progress() -> (indexed: Int, total: Int) {
        let model = embedder?.model ?? ""
        return store.read { db in
            let total = try Int.fetchOne(db, sql: "SELECT count(*) FROM days") ?? 0
            let indexed = try Int.fetchOne(db, sql: "SELECT count(*) FROM days WHERE embedded_model = ?", arguments: [model]) ?? 0
            return (indexed, total)
        } ?? (0, 0)
    }

    // MARK: Setup

    /// Downloads the model if needed, loads it and starts indexing. Safe to call repeatedly.
    func prepare() async {
        if state == .ready { return }
        if preparing == nil {
            preparing = Task {
                await self.run()
                self.preparing = nil
            }
        }
        await preparing?.value
    }

    /// Loads the model only when it is already on disk, so launching never starts a download by itself.
    func prepareIfInstalled() async {
        if isInstalled {
            await prepare()
        }
    }

    private func run() async {
        do {
            let configuration = Embedder.Configuration(idleUnload: .seconds(300))
            if !ModelStore.isReady(Self.capabilities, in: directory) {
                state = .downloading(0)
                try await ModelStore.prepare(Self.capabilities, to: directory, configuration: configuration) { step in
                    Task { @MainActor in
                        guard self.embedder == nil else { return }
                        switch step {
                        case .downloading: self.state = .downloading(step.fraction)
                        case .preparing: self.state = .loading
                        }
                    }
                }
            }
            state = .loading
            let loaded = try await Embedder.load(from: directory, configuration: configuration)
            embedder = .gemma(loaded)
            state = .ready
            reindex()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: Indexing

    /// Embeds every day whose passage changed since it was last embedded. One passage per day.
    func reindex() {
        guard indexing == nil, let embedder else { return }
        indexing = Task {
            defer { self.indexing = nil }
            while !Task.isCancelled {
                let pending: [(date: String, text: String)] = self.store.read { db in
                    try Row.fetchAll(
                        db,
                        sql: "SELECT date, search_text FROM days WHERE embedded_model IS NOT ? ORDER BY modified LIMIT 32",
                        arguments: [embedder.model]
                    ).map { (date: $0["date"] as String, text: $0["search_text"] as String) }
                } ?? []
                guard !pending.isEmpty else { break }
                guard let vectors = try? await embedder.embedDocuments(pending.map(\.text)), vectors.count == pending.count else {
                    break
                }
                self.store.write { db in
                    for (item, vector) in zip(pending, vectors) {
                        let current = try String.fetchOne(db, sql: "SELECT search_text FROM days WHERE date = ?", arguments: [item.date])
                        guard current == item.text else { continue }
                        try db.execute(sql: "DELETE FROM vectors WHERE date = ?", arguments: [item.date])
                        if let vector, let packed = Vectors.pack(vector) {
                            try db.execute(
                                sql: """
                                    INSERT INTO vectors (date, position, model, start, end, fingerprint, vector)
                                    VALUES (?, 0, ?, 0, ?, ?, ?)
                                    """,
                                arguments: [item.date, embedder.model, item.text.utf16.count, Vectors.fingerprint(item.text), packed]
                            )
                        }
                        try db.execute(sql: "UPDATE days SET embedded_model = ? WHERE date = ?", arguments: [embedder.model, item.date])
                    }
                }
            }
        }
    }

    // MARK: Meaning search

    /// Day keys ranked by similarity to the query, cut by the relevance thresholds. Empty until ready.
    func meaning(_ query: String, filter: SearchFilter) async -> [String] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let embedder, key.count >= 2 else { return [] }
        let vector: [Float]
        if let index = queryCache.firstIndex(where: { $0.query == key }) {
            let entry = queryCache.remove(at: index)
            queryCache.append(entry)
            vector = entry.vector
        } else {
            guard let made = try? await embedder.embedQuery(key) else { return [] }
            queryCache.append((key, made))
            if queryCache.count > 16 {
                queryCache.removeFirst(queryCache.count - 16)
            }
            vector = made
        }
        let near = store.read { db in
            try Vectors.nearest(db, to: vector, model: embedder.model, filter: filter, limit: SearchEngine.limit * 2)
        } ?? []
        #if DEBUG
        print("meaning '\(key)':", near.prefix(6).map { "\($0.date) \(String(format: "%.3f", $0.score))" }.joined(separator: ", "))
        #endif
        return embedder.relevant(near).map(\.date)
    }

    func enteredBackground() async {
        await embedder?.unload()
    }
}
