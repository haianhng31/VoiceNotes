import Foundation
import Gemmbeddings

/// The embedding model behind closures, as River wraps it, so the rest of the app never touches the
/// package directly and tests can swap in a fake. Carries the relevance thresholds too.
struct TextEmbedder {
    /// Identifies the model and vector size; stored with every vector so a model change re-embeds.
    let model: String
    /// A meaning match must score at least this much...
    let minimumScore: Float
    /// ...and sit within this distance of the best hit.
    let margin: Float
    let embedDocuments: ([String]) async throws -> [[Float]?]
    let embedQuery: (String) async throws -> [Float]
    let unload: () async -> Void

    func relevant(_ matches: [Vectors.Match]) -> [Vectors.Match] {
        let passing = matches.filter { $0.score >= minimumScore }
        guard let best = passing.first?.score else { return [] }
        return passing.filter { $0.score >= best - margin }
    }

    /// EmbeddingGemma 2 through Gemmbeddings. Thresholds start from River's values.
    static func gemma(_ embedder: Embedder) -> TextEmbedder {
        TextEmbedder(
            model: "embeddinggemma-2/\(embedder.dimensions.rawValue)",
            minimumScore: 0.68,
            margin: 0.05,
            embedDocuments: { texts in
                let results = try await embedder.embeddings(texts.map { Input.document($0) }).collect()
                return results.map { try? $0.get() }
            },
            embedQuery: { text in
                try await embedder.embed(Input.query(text))
            },
            unload: {
                await embedder.unload()
            }
        )
    }
}
