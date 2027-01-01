import AppKit
import CryptoKit
import Network
import Security

// OpenAI's public-client flow for local apps. Never use a Codex login or a partner secret.
enum PlanIssue: LocalizedError {
    case cancelled, invalid, access, keychain, offline, timeout, revoke, busy
    var errorDescription: String? {
        switch self {
        case .cancelled: "Sign-in cancelled. Continue with text or try again."
        case .invalid: "Couldn’t verify ChatGPT sign-in. Start a fresh sign-in."
        case .access: "No eligible ChatGPT plan connection. Sign in again or use an API key."
        case .keychain: "Mac Keychain couldn’t open or save this connection. Check Keychain access and retry."
        case .offline: "Couldn’t reach OpenAI. Check the network and retry."
        case .timeout: "Sign-in timed out. Try again when you’re ready."
        case .revoke: "Signed out locally. Revocation wasn’t confirmed. Check connected apps in ChatGPT settings."
        case .busy: "Another sign-in or account change is in progress. Please wait."
        }
    }
}

private extension Data {
    var urlEncoded: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    init(urlEncoded string: String) throws {
        let base = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let bytes = Data(base64Encoded: base + String(repeating: "=", count: (4 - base.utf8.count % 4) % 4)),
              !bytes.isEmpty, bytes.urlEncoded == string else { throw PlanIssue.invalid }
        self = bytes
    }
}

struct PlanAttempt {
    private static func random() -> String {
        Data((0..<32).map { _ in UInt8.random(in: 0...255) }).urlEncoded
    }
    let state = random(), nonce = random(), verifier = random()
    let client: String?
    static let resource = "https://api.openai.com/v1"
    static let auth = "https://auth.openai.com"
    static let registration = "dynamic_agent_client"

    func authorization(host: String, redirect: String) throws -> URL {
        var url = URLComponents(string: Self.auth + "/api/accounts/authorize")!
        var query = [
            "client_id": client ?? Self.registration, "ext_agent_host_id": host,
            "response_type": "code", "redirect_uri": redirect,
            "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
            "resource": Self.resource, "state": state, "nonce": nonce,
            "code_challenge_method": "S256",
            "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).urlEncoded
        ]
        if client == nil { query["agent_name_hint"] = "AxisZero OS" }
        url.queryItems = query.map(URLQueryItem.init)
        guard let result = url.url else { throw PlanIssue.invalid }
        return result
    }

    func callback(_ target: String) throws -> (code: String, client: String) {
        guard target.hasPrefix("/auth/callback?"), let url = URLComponents(string: target),
              url.fragment == nil, let query = url.queryItems else { throw PlanIssue.invalid }
        var values = [String: String]()
        for item in query {
            guard values[item.name] == nil else { throw PlanIssue.invalid }
            values[item.name] = item.value ?? ""
        }
        guard values["state"] == state else { throw PlanIssue.invalid }
        if values["error"] != nil { throw PlanIssue.cancelled }
        guard let issued = values["client_id"] ?? client, !issued.isEmpty, issued != Self.registration,
              client == nil || issued == client, let code = values["code"], !code.isEmpty else {
            throw PlanIssue.invalid
        }
        return (code, issued)
    }

    // The ID token is trusted only after Security verifies the signature using the issuer's public key.
    func identity(_ jwt: String, client: String, keys: Data) throws -> (subject: String, email: String?) {
        struct Header: Decodable { let alg, kid: String }
        struct Key: Decodable { let kid, kty, n, e: String; let alg, use: String? }
        struct KeySet: Decodable { let keys: [Key] }
        struct Claims: Decodable { let iss, sub, nonce: String; let exp: Double; let email, azp: String? }
        let parts = jwt.components(separatedBy: ".")
        guard parts.count == 3 else { throw PlanIssue.invalid }
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: Data(urlEncoded: parts[0]))
        guard header.alg == "RS256",
              let jwk = try decoder.decode(KeySet.self, from: keys).keys.first(where: {
                  $0.kid == header.kid && $0.kty == "RSA" && ($0.alg == nil || $0.alg == "RS256")
                      && ($0.use == nil || $0.use == "sig")
              }) else { throw PlanIssue.invalid }

        // SecKey expects PKCS #1 DER. Encode the two unsigned JWK fields as positive INTEGERs.
        func field(_ tag: UInt8, _ bytes: Data) -> Data {
            let size = bytes.count
            let length: [UInt8] = size < 128 ? [UInt8(size)] : size < 256 ? [0x81, UInt8(size)]
                : [0x82, UInt8(size >> 8), UInt8(size & 255)]
            return Data([tag] + length) + bytes
        }
        func integer(_ data: Data) -> Data {
            field(2, data.first! >= 128 ? Data([0]) + data : data)
        }
        let n = try Data(urlEncoded: jwk.n), e = try Data(urlEncoded: jwk.e)
        guard (256...1024).contains(n.count), e.count <= 8 else { throw PlanIssue.invalid }
        let attrs = [kSecAttrKeyClass: kSecAttrKeyClassPublic, kSecAttrKeyType: kSecAttrKeyTypeRSA] as CFDictionary
        guard let key = SecKeyCreateWithData(field(48, integer(n) + integer(e)) as CFData, attrs, nil),
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                  Data((parts[0] + "." + parts[1]).utf8) as CFData, try Data(urlEncoded: parts[2]) as CFData, nil)
        else { throw PlanIssue.invalid }
        let body = try Data(urlEncoded: parts[1])
        let claims = try decoder.decode(Claims.self, from: body)
        let audience = (try JSONSerialization.jsonObject(with: body) as? [String: Any])?["aud"]
        let audiences = audience as? [String] ?? [audience as? String ?? ""]
        guard claims.iss == Self.auth, claims.nonce == nonce, !claims.sub.isEmpty,
              claims.exp > Date().timeIntervalSince1970, audiences.contains(client),
              (claims.azp == nil && audiences.count == 1) || claims.azp == client else { throw PlanIssue.invalid }
        return (claims.sub, claims.email)
    }
}

// Listen only for the current sign-in on a random IPv4 loopback port.
@MainActor
private final class PlanCallback {
    private var pending: [ObjectIdentifier: (socket: NWConnection, timeout: Task<Void, Never>)] = [:]
    private let attempt: PlanAttempt
    private let host: String
    private let listener: NWListener
    private typealias Reply = (code: String, client: String, redirect: String)
    private let stream = AsyncThrowingStream<Reply, Error>.makeStream()

    init(attempt: PlanAttempt, host: String) throws {
        self.attempt = attempt
        self.host = host
        let tcp = NWParameters.tcp
        tcp.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: tcp)
    }

    func wait() async throws -> (code: String, client: String, redirect: String) {
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    guard !self.closed, let port = self.listener.port,
                          let url = try? self.attempt.authorization(host: self.host, redirect: self.redirect(port)),
                          NSWorkspace.shared.open(url) else {
                        self.stream.continuation.finish(throwing: PlanIssue.invalid)
                        return
                    }
                case .failed: self.stream.continuation.finish(throwing: PlanIssue.invalid)
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] socket in
            Task { @MainActor in
                guard let self, !self.closed, self.pending.count < 4 else { socket.cancel(); return }
                let timeout = Task<Void, Never> { [weak self] in
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }
                    self?.close(socket)
                }
                self.pending[ObjectIdentifier(socket)] = (socket, timeout)
                socket.start(queue: .main)
                self.read(socket, data: Data())
            }
        }
        let timeout = Task {
            try await Task.sleep(for: .seconds(180))
            stream.continuation.finish(throwing: PlanIssue.timeout)
        }
        defer {
            closed = true
            timeout.cancel()
            for entry in pending.values { close(entry.socket) }
            listener.cancel()
            stream.continuation.finish()
        }
        try Task.checkCancellation()
        listener.start(queue: .main)
        for try await result in stream.stream { return result }
        throw CancellationError()
    }

    private func close(_ socket: NWConnection) {
        pending.removeValue(forKey: ObjectIdentifier(socket))?.timeout.cancel()
        socket.cancel()
    }

    private var closed = false
    private func redirect(_ port: NWEndpoint.Port) -> String { "http://127.0.0.1:\(port)/auth/callback" }

    private func read(_ socket: NWConnection, data: Data) {
        socket.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] chunk, _, end, error in
            Task { @MainActor in
                guard let self, !self.closed, self.pending[ObjectIdentifier(socket)] != nil else {
                    socket.cancel()
                    return
                }
                let data = data + (chunk ?? Data())
                if error == nil, !end, data.count < 16384, data.range(of: Data("\r\n\r\n".utf8)) == nil {
                    self.read(socket, data: data)
                    return
                }
                guard error == nil, data.count <= 16384,
                      let boundary = data.range(of: Data("\r\n\r\n".utf8)),
                      let request = String(data: data[..<boundary.lowerBound], encoding: .utf8),
                      let port = self.listener.port else { self.close(socket); return }
                let lines = request.components(separatedBy: "\r\n")
                let parts = lines[0].split(separator: " ")
                guard parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/auth/callback?"),
                      lines.dropFirst().map({ $0.lowercased() }).filter({ $0.hasPrefix("host:") }) == ["host: 127.0.0.1:\(port)"]
                else { self.close(socket); return }
                do {
                    let result = try self.attempt.callback(String(parts[1]))
                    self.closed = true
                    self.reply(socket, accepted: true)
                    self.stream.continuation.yield((result.code, result.client, self.redirect(port)))
                    self.stream.continuation.finish()
                } catch {
                    self.reply(socket, accepted: false)
                    if case PlanIssue.cancelled = error {
                        self.closed = true
                        self.stream.continuation.finish(throwing: error)
                    }
                }
            }
        }
    }

    private func reply(_ socket: NWConnection, accepted: Bool) {
        let status = accepted ? "200 OK" : "400 Bad Request"
        let body = accepted ? "Return to AxisZero OS to finish connecting." : "Sign-in not accepted. Return to AxisZero OS."
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n\(body)"
        socket.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.close(socket) }
        })
    }
}

private enum PlanTransport {
    static func fetch(_ address: String, form: [String: String]? = nil, token: String? = nil) async throws -> Data {
        let session = Provider.session()
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: 20)
        if let form {
            var components = URLComponents()
            components.queryItems = form.map(URLQueryItem.init)
            request.httpMethod = "POST"
            request.httpBody = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        if let token {
            try Provider.validate(token)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let result: (Data, URLResponse)
        do { result = try await session.data(for: request) }
        catch { try Task.checkCancellation(); throw PlanIssue.offline }
        guard let response = result.1 as? HTTPURLResponse else { throw PlanIssue.invalid }
        if response.statusCode == 429 { throw ConnectionFailure.limit }
        guard response.statusCode == 200 else { throw response.statusCode >= 500 ? PlanIssue.offline : PlanIssue.access }
        return result.0
    }
}

struct PlanTokens: Codable {
    let access_token: String
    let refresh_token: String?
    let scope: String?
    let token_type: String
    let expires_in: Int
    let id_token: String?

    func validated(previous: PlanTokens? = nil) throws -> PlanTokens {
        let grant = scope ?? previous?.scope ?? ""
        let refresh = refresh_token ?? previous?.refresh_token
        guard token_type.lowercased() == "bearer", !access_token.isEmpty, expires_in > 0,
              let refresh, !refresh.isEmpty,
              grant.split(separator: " ").contains("chatgpt.tokens.use.direct") else { throw PlanIssue.access }
        return PlanTokens(access_token: access_token, refresh_token: refresh, scope: grant,
                          token_type: token_type, expires_in: expires_in, id_token: id_token ?? previous?.id_token)
    }
}

@MainActor
final class ChatGPTPlan {
    private struct Account: Codable {
        let client, subject, label, model: String
        var tokens: PlanTokens?
        var expiry: Date
    }
    private struct Registry: Codable {
        var accounts: [Account] = []
        var active: String?
    }
    private var busy = false
    private(set) var accountLabel: String?
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.dukeonai.AxisZero.ChatGPT",
        kSecAttrAccount as String: "plan-connections"
    ]

    private func load() throws -> Registry {
        var search = query
        search[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return Registry() }
        guard status == errSecSuccess, let bytes = item as? Data,
              let registry = try? JSONDecoder().decode(Registry.self, from: bytes) else { throw PlanIssue.keychain }
        return registry
    }

    private func save(_ registry: Registry) throws {
        let update = [kSecValueData as String: try JSONEncoder().encode(registry)]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = update[kSecValueData as String]
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw PlanIssue.keychain }
    }

    private func choose(_ registry: Registry) throws -> Account? {
        let alert = NSAlert()
        alert.messageText = "Continue with ChatGPT"
        alert.informativeText = "Sign in through your browser. Requests use your eligible ChatGPT plan or credits. Manage limits in ChatGPT settings. This Mac saves the connection in Keychain."
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 28))
        if !registry.accounts.isEmpty {
            for account in registry.accounts { picker.addItem(withTitle: account.label) }
            picker.addItem(withTitle: "Add another account or workspace")
            if let index = registry.accounts.firstIndex(where: { $0.client == registry.active }) {
                picker.selectItem(at: index)
            }
            alert.accessoryView = picker
        }
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { throw PlanIssue.cancelled }
        let index = picker.indexOfSelectedItem
        return registry.accounts.indices.contains(index) ? registry.accounts[index] : nil
    }

    private func token(_ form: [String: String]) async throws -> PlanTokens {
        let body = try await PlanTransport.fetch(PlanAttempt.auth + "/api/accounts/oauth/token", form: form)
        guard let result = try? JSONDecoder().decode(PlanTokens.self, from: body) else { throw PlanIssue.invalid }
        return result
    }

    static func selectModel(_ body: Data) throws -> String {
        struct Model: Decodable { let slug, visibility: String }
        struct Catalog: Decodable { let models: [Model] }
        guard let catalog = try? JSONDecoder().decode(Catalog.self, from: body),
              let model = catalog.models.first(where: { $0.visibility == "list" && !$0.slug.isEmpty })
        else { throw PlanIssue.access }
        return model.slug
    }

    func signIn() async throws -> String {
        guard !busy else { throw PlanIssue.busy }
        busy = true
        defer { busy = false }
        var registry = try load()
        let account = try choose(registry)
        let key = "chatGPTAgentHostID"
        let host = UserDefaults.standard.string(forKey: key) ?? "urn:uuid:" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(host, forKey: key)
        let attempt = PlanAttempt(client: account?.client)
        let callback = try await PlanCallback(attempt: attempt, host: host).wait()
        try Task.checkCancellation()
        let tokens = try await token([
            "grant_type": "authorization_code", "client_id": callback.client, "code": callback.code,
            "redirect_uri": callback.redirect, "code_verifier": attempt.verifier, "resource": PlanAttempt.resource
        ]).validated()
        guard let id = tokens.id_token else { throw PlanIssue.invalid }
        let expiry = Date().addingTimeInterval(TimeInterval(tokens.expires_in))
        let keys = try await PlanTransport.fetch(PlanAttempt.auth + "/.well-known/jwks.json")
        guard let identity = try? attempt.identity(id, client: callback.client, keys: keys),
              account == nil || identity.subject == account?.subject else { throw PlanIssue.invalid }
        let existing = registry.accounts.firstIndex { $0.client == callback.client }
        if let existing, registry.accounts[existing].subject != identity.subject { throw PlanIssue.invalid }
        let models = try await PlanTransport.fetch(PlanAttempt.resource + "/models", token: tokens.access_token)
        let model = try Self.selectModel(models)
        let label = (identity.email ?? "ChatGPT") + " · \(1 + (existing ?? registry.accounts.count))"
        let next = Account(client: callback.client, subject: identity.subject, label: label, model: model,
                           tokens: tokens, expiry: expiry)
        if let existing { registry.accounts[existing] = next } else { registry.accounts.append(next) }
        registry.active = callback.client
        try Task.checkCancellation()
        try save(registry)
        accountLabel = label
        return model
    }

    func access() async throws -> (token: String, model: String) {
        guard !busy else { throw PlanIssue.busy }
        busy = true
        defer { busy = false }
        var registry = try load()
        guard let index = registry.accounts.firstIndex(where: { $0.client == registry.active }),
              var tokens = registry.accounts[index].tokens, let refresh = tokens.refresh_token else {
            throw PlanIssue.access
        }
        let account = registry.accounts[index]
        try Task.checkCancellation()
        if account.expiry.timeIntervalSinceNow < 90 {
            // Finish an in-flight rotation even when the caller cancels. Never send its cancelled prompt.
            let rotation = Task { try await token(["grant_type": "refresh_token", "refresh_token": refresh,
                "client_id": account.client, "resource": PlanAttempt.resource]) }
            tokens = try await rotation.value.validated(previous: tokens)
            registry.accounts[index].tokens = tokens
            registry.accounts[index].expiry = Date().addingTimeInterval(TimeInterval(tokens.expires_in))
            try save(registry)
        }
        try Task.checkCancellation()
        accountLabel = account.label
        return (tokens.access_token, account.model)
    }

    func signOut() async throws {
        guard !busy else { throw PlanIssue.busy }
        busy = true
        defer { busy = false }
        var registry = try load()
        guard let index = registry.accounts.firstIndex(where: { $0.client == registry.active }) else { return }
        let account = registry.accounts[index]
        registry.accounts[index].tokens = nil
        registry.active = nil
        try save(registry)
        accountLabel = nil
        guard let refresh = account.tokens?.refresh_token else { return }
        let form = ["token": refresh, "token_type_hint": "refresh_token", "client_id": account.client]
        for attempt in 0...1 {
            do {
                _ = try await PlanTransport.fetch(PlanAttempt.auth + "/api/accounts/oauth/revoke", form: form)
                return
            } catch PlanIssue.offline where attempt == 0 {
                do { try await Task.sleep(for: .seconds(1)) } catch { throw PlanIssue.revoke }
            } catch { throw PlanIssue.revoke }
        }
    }
}
