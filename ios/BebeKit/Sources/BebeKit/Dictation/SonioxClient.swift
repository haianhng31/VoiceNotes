import Foundation

enum SonioxError: LocalizedError {
    case missingAPIKey
    case http(Int, String)
    case badResponse
    case jobFailed(String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "Add a Soniox API key in Settings"
        case .http(let code, let body): "Soniox answered \(code): \(body.prefix(120))"
        case .badResponse: "Unexpected answer from Soniox"
        case .jobFailed(let message): message
        case .timedOut: "Transcription took too long"
        }
    }
}

/// Speech to text through Soniox's file API, the same flow VoiceNotes uses:
/// upload the recording, start a transcription, wait for it, read the text, then delete both.
struct SonioxClient {
    static let baseURL = URL(string: "https://api.soniox.com")!
    static let model = "stt-async-v5"

    let apiKey: String

    func transcribe(wav: URL, languageHints: [String]) async throws -> String {
        let fileID = try await upload(wav)
        do {
            let jobID = try await start(fileID: fileID, languageHints: languageHints)
            do {
                try await wait(for: jobID)
                let text = try await transcript(jobID)
                await delete("/v1/transcriptions/\(jobID)")
                await delete("/v1/files/\(fileID)")
                return text
            } catch {
                await delete("/v1/transcriptions/\(jobID)")
                throw error
            }
        } catch {
            await delete("/v1/files/\(fileID)")
            throw error
        }
    }

    private func upload(_ wav: URL) async throws -> String {
        var request = try request(path: "/v1/files", method: "POST")
        let boundary = "Journal-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(wav.lastPathComponent)\"\r\n".utf8))
        body.append(Data("Content-Type: audio/wav\r\n\r\n".utf8))
        body.append(try Data(contentsOf: wav))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let data = try await perform(request, body: body)
        guard let id = Self.object(data)?["id"] as? String else { throw SonioxError.badResponse }
        return id
    }

    private func start(fileID: String, languageHints: [String]) async throws -> String {
        var request = try request(path: "/v1/transcriptions", method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = ["model": Self.model, "file_id": fileID]
        if !languageHints.isEmpty {
            payload["language_hints"] = languageHints
        }
        let data = try await perform(request, body: try JSONSerialization.data(withJSONObject: payload))
        guard let id = Self.object(data)?["id"] as? String else { throw SonioxError.badResponse }
        return id
    }

    private func wait(for jobID: String) async throws {
        for attempt in 0..<180 {
            let data = try await perform(try request(path: "/v1/transcriptions/\(jobID)", method: "GET"))
            guard let json = Self.object(data), let status = json["status"] as? String else { throw SonioxError.badResponse }
            switch status {
            case "completed":
                return
            case "error":
                throw SonioxError.jobFailed(json["error_message"] as? String ?? "Transcription failed")
            default:
                try await Task.sleep(for: .milliseconds(attempt < 10 ? 500 : 1000))
            }
        }
        throw SonioxError.timedOut
    }

    private func transcript(_ jobID: String) async throws -> String {
        let data = try await perform(try request(path: "/v1/transcriptions/\(jobID)/transcript", method: "GET"))
        guard let json = Self.object(data) else { throw SonioxError.badResponse }
        if let tokens = json["tokens"] as? [[String: Any]] {
            return tokens.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let text = json["text"] as? String else { throw SonioxError.badResponse }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func delete(_ path: String) async {
        guard let request = try? request(path: path, method: "DELETE") else { return }
        _ = try? await perform(request)
    }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func request(path: String, method: String) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw SonioxError.missingAPIKey }
        var request = URLRequest(url: Self.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func perform(_ request: URLRequest, body: Data? = nil) async throws -> Data {
        let data: Data
        let response: URLResponse
        if let body {
            (data, response) = try await URLSession.shared.upload(for: request, from: body)
        } else {
            (data, response) = try await URLSession.shared.data(for: request)
        }
        guard let http = response as? HTTPURLResponse else { throw SonioxError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let json = Self.object(data)
            let message = (json?["message"] as? String) ?? (json?["error"] as? String) ?? String(decoding: data, as: UTF8.self)
            throw SonioxError.http(http.statusCode, message)
        }
        return data
    }
}
