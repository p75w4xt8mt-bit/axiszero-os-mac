import Foundation
import OSLog

struct ConnectionFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }

    static let invalid = ConnectionFailure("The provider returned an unexpected reply. Try again or use Sample mode.")
    static let offline = ConnectionFailure("Couldn’t reach the provider securely. Check your network or use Sample mode.")
    static let limit = ConnectionFailure("Usage limit reached. Choose Manage usage to check your plan or this app’s limit.")
}

struct ProviderKey: Equatable {
    let rawValue: String
    static let elevenLabs = ProviderKey(rawValue: "ElevenLabs")

    func checkVoice(_ key: String) async throws {
        let json = try await Provider.json(checkRequest(key))
        guard let token = json["token"] as? String, !token.isEmpty else { throw ConnectionFailure.invalid }
    }

    func checkRequest(_ key: String) throws -> URLRequest {
        guard self == .elevenLabs else { throw ConnectionFailure.invalid }
        try Provider.validate(key)
        var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/single-use-token/realtime_scribe?max_session_duration_seconds=60")!)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        return request
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Provider {
    static func complete(_ raw: String) throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 32_768 else { throw ConnectionFailure.invalid }
        return text
    }

    static func json(_ request: URLRequest) async throws -> [String: Any] {
        let session = session()
        defer { session.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(for: request)
            try requireOK(response, plan: false)
            var buffer = Data()
            for try await byte in bytes {
                guard buffer.count < 2_000_000 else { throw ConnectionFailure.invalid }
                buffer.append(byte)
            }
            try Task.checkCancellation()
            guard let object = (try? JSONSerialization.jsonObject(with: buffer)) as? [String: Any] else {
                throw ConnectionFailure.invalid
            }
            return object
        } catch let error as ConnectionFailure { throw error }
        catch { throw ConnectionFailure.offline }
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 90
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    static func validate(_ key: String) throws {
        guard (8...16384).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ConnectionFailure("Enter a valid credential without spaces or line breaks.")
        }
    }

    static func requireOK(_ response: URLResponse, plan: Bool) throws {
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return
        case 400: throw ConnectionFailure("The provider rejected this request. Check the model and your input.")
        case 500...599: throw ConnectionFailure("The provider is unavailable. Try again later or use Sample mode.")
        case 401, 403:
            throw ConnectionFailure(plan
                ? "Access unavailable. Check your ChatGPT account and plan eligibility, or use Sample mode."
                : "Access denied. Check the key and its permissions, or use Sample mode.")
        case 402, 429:
            throw plan ? ConnectionFailure.limit : ConnectionFailure("Check your provider’s credits and usage limits before retrying.")
        case 404: throw ConnectionFailure("Model unavailable. Check access or use Sample mode.")
        default: throw ConnectionFailure.offline
        }
    }

    static func request(token: String, model: String, instructions: String, input: String,
                        url: URL = URL(string: "https://api.openai.com/v1/responses")!) throws -> URLRequest {
        try validate(token)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "instructions": instructions, "stream": true, "store": false,
            "input": [["role": "user", "content": input]]
        ])
        return request
    }

    private static let log = Logger(subsystem: "com.dukeonai.AxisZero", category: "Responses")

    // Only confirmed completions can supply a reply. ChatGPT can return a single JSON
    // response even when streaming was requested. Never surface the raw response body.
    static func finalJSON(_ data: Data, plan: Bool) throws -> String {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ConnectionFailure("The provider returned neither a stream nor a JSON response.")
        }
        if let error = json["error"] as? [String: Any] {
            if plan, error["code"] as? String == "subscription_sharing_usage_limit_exceeded" {
                throw ConnectionFailure.limit
            }
            throw ConnectionFailure("The model returned an error. Check access and usage before retrying.")
        }
        if json["type"] as? String == "response.completed", let response = json["response"] as? [String: Any] {
            return try completed(response, deltas: "")
        }
        guard json["object"] as? String == "response" else {
            throw ConnectionFailure("The provider returned JSON in an unsupported format.")
        }
        return try completed(json, deltas: "")
    }

    private static func completed(_ response: [String: Any], deltas: String) throws -> String {
        guard response["status"] as? String == "completed",
              response["error"] == nil || response["error"] is NSNull else {
            throw ConnectionFailure("The provider did not confirm a successful response.")
        }
        let output = response["output"] as? [[String: Any]] ?? []
        let texts = output.filter { $0["type"] as? String == "message" && $0["role"] as? String == "assistant" }
            .flatMap { $0["content"] as? [[String: Any]] ?? [] }
            .filter { $0["type"] as? String == "output_text" }
            .compactMap { $0["text"] as? String }
        if !texts.isEmpty { return try complete(texts.joined(separator: "\n")) }
        // Some streams deliver text only in deltas. Never expose them before completion.
        guard !deltas.isEmpty else { throw ConnectionFailure("The model completed the request without a text reply.") }
        return try complete(deltas)
    }

    static func reply(_ line: String, plan: Bool, deltas: inout String) throws -> String? {
        // AsyncBytes.lines skips blank separators. OpenAI sends one JSON payload per data line.
        guard line.hasPrefix("data:") else { return nil }
        let data = Data(line.dropFirst(5).utf8)
        guard let event = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = event["type"] as? String else {
            throw ConnectionFailure("The response stream contained an unreadable event.")
        }
        let response = event["response"] as? [String: Any]
        switch type {
        case "response.output_text.delta":
            guard let delta = event["delta"] as? String, deltas.utf8.count + delta.utf8.count <= 32_768 else {
                throw ConnectionFailure.invalid
            }
            deltas += delta
            return nil
        case "response.completed":
            guard let response else { throw ConnectionFailure.invalid }
            return try completed(response, deltas: deltas)
        case "response.failed", "error", "response.incomplete", "response.cancelled":
            let problem = (response?["error"] ?? event["error"]) as? [String: Any] ?? event
            if plan, problem["code"] as? String == "subscription_sharing_usage_limit_exceeded" {
                throw ConnectionFailure.limit
            }
            throw ConnectionFailure("No complete reply. Check model access and usage before retrying.")
        default: return nil
        }
    }

    static func send(_ request: URLRequest, plan: Bool) async throws -> String {
        let session = session()
        defer { session.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(for: request)
            try requireOK(response, plan: plan)
            var deltas = ""
            var total = 0
            var document = Data()
            for try await line in bytes.lines {
                try Task.checkCancellation()
                total += line.utf8.count + 1
                guard total <= 2_000_000 else { throw ConnectionFailure.invalid }
                if !document.isEmpty || (deltas.isEmpty && line.trimmingCharacters(in: .whitespaces).hasPrefix("{")) {
                    document.append(contentsOf: line.utf8)
                    document.append(10)
                } else if let text = try reply(line, plan: plan, deltas: &deltas) {
                    if response.mimeType != "text/event-stream" { log.notice("Completed event stream with alternate content type") }
                    return text
                }
            }
            try Task.checkCancellation()
            if !document.isEmpty {
                let result = try finalJSON(document, plan: plan)
                log.notice("Completed a single JSON response")
                return result
            }
            throw ConnectionFailure("The stream ended before the model finished replying.")
        } catch let error as ConnectionFailure { throw error }
        catch { throw ConnectionFailure.offline }
    }
}
