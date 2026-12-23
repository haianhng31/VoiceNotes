import Foundation

/// One recording in, text out, while the app is open. Used when dictating into a day's note, with the
/// same Soniox key, language hints and vocabulary as voice notes.
enum QuickTranscription {
    static func run(wav: URL, settings: AppSettings) async throws -> String {
        let client = SonioxClient(apiKey: settings.apiKey)

        let (upload, boundary) = try client.uploadRequest()
        let body = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString).multipart")
        try SonioxClient.writeMultipart(wav: wav, boundary: boundary, to: body)
        defer { try? FileManager.default.removeItem(at: body) }
        let fileId = try id(from: await URLSession.shared.upload(for: upload, fromFile: body))

        do {
            let (create, payload) = try client.createRequest(
                fileId: fileId, terms: settings.vocabularyTerms, languageHints: settings.languageHintList,
                reference: UUID().uuidString
            )
            let transcriptionId = try id(from: await URLSession.shared.upload(for: create, from: payload))
            let text = try await wait(for: transcriptionId, client: client)
            await client.delete(transcriptionId: transcriptionId)
            await client.deleteFile(fileId: fileId)
            return text
        } catch {
            await client.deleteFile(fileId: fileId)
            throw error
        }
    }

    private static func wait(for transcriptionId: String, client: SonioxClient) async throws -> String {
        for _ in 0..<240 {
            switch try await client.status(transcriptionId: transcriptionId) {
            case .completed:
                return try await client.transcript(transcriptionId: transcriptionId)
            case .error(let message):
                throw SonioxError.jobFailed(message)
            case .queued:
                try await Task.sleep(for: .milliseconds(700))
            }
        }
        throw SonioxError.jobFailed("Transcription took too long")
    }

    private static func id(from result: (Data, URLResponse)) throws -> String {
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else { throw SonioxError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw SonioxError.http(http.statusCode, SonioxClient.parseError(data) ?? String(decoding: data, as: UTF8.self))
        }
        guard let id = SonioxClient.parseId(data) else { throw SonioxError.badResponse }
        return id
    }
}
