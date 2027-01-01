import Foundation

enum APIFormat: String, CaseIterable {
    case chat = "OpenAI Chat Completions"
    case messages = "Anthropic Messages"
    case responses = "OpenAI Responses"

    var path: String {
        switch self {
        case .chat: "chat/completions"
        case .messages: "messages"
        case .responses: "responses"
        }
    }
}

enum APIService: String, CaseIterable {
    case custom = "Custom endpoint"
    case openAI = "OpenAI"
    case anthropic = "Anthropic (Claude)"
    case grok = "xAI (Grok)"

    var defaults: (base: String, model: String, format: APIFormat) {
        switch self {
        case .custom: ("", "", .chat)
        case .openAI: ("https://api.openai.com/v1", "gpt-5.4-mini", .responses)
        case .anthropic: ("https://api.anthropic.com/v1", "claude-sonnet-5-6", .messages)
        case .grok: ("https://api.x.ai/v1", "grok-4.7", .chat)
        }
    }
}

enum ModelConnection: Equatable {
    case sample, plan, claude(ClaudeCode.Account), api(ModelAPI)

    var salesRewriteAPI: ModelAPI? {
        if case .api(let api) = self { return api }
        return nil
    }

    var label: String {
        switch self {
        case .sample: "Sample mode"
        case .plan: "ChatGPT plan"
        case .claude(let account): account.label
        case .api(let api): api.service == .custom ? "Custom API" : api.name
        }
    }

    var recipient: String {
        switch self {
        case .sample: "this Mac"
        case .plan: "OpenAI"
        case .claude(let account): account.recipient
        case .api(let api): api.name
        }
    }
}

struct ModelAPI: Equatable {
    let service: APIService
    let base: URL
    let format: APIFormat
    let model: String

    var name: String { service == .custom ? base.host() ?? service.rawValue : service.rawValue }
    var destination: URL { base.appending(path: format.path) }
    var credential: ProviderKey {
        service == .custom ? .init(rawValue: "Endpoint \(base.absoluteString)") : .init(rawValue: service.rawValue)
    }

    init(_ service: APIService, model: String, base: String = "", format: APIFormat = .chat) throws {
        let config = service.defaults
        var address = service == .custom ? base.trimmingCharacters(in: .whitespaces) : config.base
        if address.hasSuffix("/") { address.removeLast() }
        if service == .custom && address.hasSuffix("/" + format.path) {
            address.removeLast(format.path.count + 1)
        }
        guard address.utf8.count <= 512,
              address.range(of: #"^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~-]+)*/?\z"#, options: .regularExpression) != nil,
              let parts = URLComponents(string: address, encodingInvalidCharacters: false),
              let host = parts.host, !host.isEmpty, !host.contains(".."),
              (1...65535).contains(parts.port ?? 443),
              !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              let url = parts.url else {
            throw ConnectionFailure("Enter an HTTPS base URL without credentials, query, or fragment.")
        }
        guard !Self.isGeminiHost(host) else {
            throw ConnectionFailure("The Gemini API is unavailable in this edition.")
        }
        guard !APIFormat.allCases.contains(where: { url.path.hasSuffix("/" + $0.path) }) else {
            throw ConnectionFailure("Match the API format to this URL, or enter the base URL.")
        }
        guard (1...200).contains(model.utf8.count),
              model.utf8.allSatisfy({ (33...126).contains($0) }), !model.contains(where: { "?#%\\".contains($0) }),
              !model.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw ConnectionFailure("Enter the model ID from your provider, without spaces.")
        }
        self.service = service
        self.model = model
        self.base = url
        self.format = service == .custom ? format : config.format
    }

    static func isGeminiHost(_ host: String) -> Bool {
        let domain = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return domain == "generativelanguage.googleapis.com" || domain.hasSuffix(".generativelanguage.googleapis.com")
    }

    private func authorized(_ url: URL, key: String) throws -> URLRequest {
        try Provider.validate(key)
        var request = URLRequest(url: url)
        if format == .messages {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func check(_ key: String) async throws {
        try await checkReply(Provider.json(checkRequest(key)))
    }

    func checkRequest(_ key: String) throws -> URLRequest {
        let list = base.appending(path: "models")
        return try authorized(format == .chat ? list : list.appending(component: model), key: key)
    }

    func checkReply(_ json: [String: Any]) throws {
        if format == .chat {
            guard let models = json["data"] as? [[String: Any]],
                  models.contains(where: { $0["id"] as? String == model || $0["id"] as? String == "models/" + model }) else {
                throw ConnectionFailure("This model wasn’t listed. Check the model ID and key permissions.")
            }
        } else {
            guard let id = json["id"] as? String, !id.isEmpty,
                  id == model || (format == .messages && json["type"] as? String == "model") else {
                throw ConnectionFailure.invalid
            }
        }
    }

    func request(key: String, instructions: String, input: String) throws -> URLRequest {
        if format == .responses {
            return try Provider.request(token: key, model: model, instructions: instructions, input: input, url: destination)
        }
        var request = try authorized(destination, key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let user = ["role": "user", "content": input]
        var body: [String: Any] = ["model": model]
        if format == .messages {
            body["system"] = instructions
            body["max_tokens"] = 2048
            body["messages"] = [user]
        } else {
            body["messages"] = [["role": "system", "content": instructions], user]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func reply(_ json: [String: Any]) throws -> String {
        guard json["error"] == nil else { throw ConnectionFailure.invalid }
        switch format {
        case .messages:
            guard json["role"] as? String == "assistant", json["stop_reason"] as? String == "end_turn",
                  let blocks = json["content"] as? [[String: Any]] else { throw ConnectionFailure.invalid }
            return try Provider.complete(blocks.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined(separator: "\n"))
        case .chat:
            guard let choice = (json["choices"] as? [[String: Any]])?.first,
                  choice["finish_reason"] as? String == "stop",
                  let message = choice["message"] as? [String: Any], message["role"] as? String == "assistant",
                  let text = message["content"] as? String else { throw ConnectionFailure.invalid }
            return try Provider.complete(text)
        case .responses: throw ConnectionFailure.invalid
        }
    }

    func respond(key: String, instructions: String, input: String) async throws -> String {
        let request = try request(key: key, instructions: instructions, input: input)
        if format == .responses { return try await Provider.send(request, plan: false) }
        return try await reply(Provider.json(request))
    }
}
