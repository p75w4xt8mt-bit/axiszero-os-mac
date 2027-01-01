import Foundation
import Security

/// Run the user's own signed CLI once per explicit request. Claude Code alone owns sign-in.
enum ClaudeCode {
    static let signIn = ConnectionFailure("Open Claude Code in Terminal and sign in there. Then check the connection again.")
    static let failed = ConnectionFailure("Claude Code couldn’t complete the request. Check your login, version and usage limits.")
    static let options = ["--safe-mode", "--strict-mcp-config",
                          "--tools", "", "--disable-slash-commands", "--no-chrome"]

    static func executable() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let locations = [home.appending(path: ".local/bin/claude"), URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
                         URL(fileURLWithPath: "/usr/local/bin/claude")]
        let rule = #"anchor apple generic and identifier "com.anthropic.claude-code" and certificate leaf[subject.OU] = "Q6L2SF6YDW""#
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement else { throw failed }
        for file in locations {
            let url = file.resolvingSymlinksInPath()
            var code: SecStaticCode?
            if FileManager.default.isExecutableFile(atPath: url.path),
               SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
               SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess { return url }
        }
        throw ConnectionFailure("Install or update the official Claude Code app for Terminal, then sign in there.")
    }

    // Claude Code owns authentication. Keep only enough status to notice a change before sending.
    struct Account: Equatable {
        let method: String
        let provider: String
        let plan: String?
        let keySource: String?
        let organization: String?
        let email: String?

        var subscription: Bool {
            method == "claude.ai" && provider == "firstParty" && keySource == nil &&
                ["pro", "max", "ultra", "team", "enterprise"].contains(plan?.lowercased() ?? "")
        }
        var label: String { subscription ? "Claude subscription" : "Claude Code · Check usage fees" }
        var recipient: String {
            provider == "firstParty" ? "Anthropic via Claude Code" : "\(provider) via Claude Code"
        }
    }

    static func account(_ data: Data) throws -> Account {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              json["loggedIn"] as? Bool == true,
              let method = json["authMethod"] as? String, !method.isEmpty, method != "none",
              let provider = json["apiProvider"] as? String, !provider.isEmpty else { throw signIn }
        return Account(method: method, provider: provider, plan: json["subscriptionType"] as? String,
                       keySource: json["apiKeySource"] as? String, organization: json["orgId"] as? String,
                       email: json["email"] as? String)
    }

    static func reply(_ data: Data) throws -> String {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              json["type"] as? String == "result", json["subtype"] as? String == "success",
              json["is_error"] as? Bool == false, json["stop_reason"] as? String == "end_turn",
              let text = json["result"] as? String else { throw failed }
        return try Provider.complete(text)
    }

    static func check() async throws -> (URL, Account) {
        let url = try executable()
        return (url, try account(await run(url, arguments: ["auth", "status", "--json"])))
    }

    @MainActor static func respond(_ instructions: String, using approved: Account, input: () throws -> String) async throws -> String {
        let (url, active) = try await check()
        guard active == approved else {
            throw ConnectionFailure("Claude Code sign-in or billing changed. Review it again in Connections.")
        }
        let arguments = ["--print", "--output-format", "json", "--no-session-persistence",
                         "--model", "sonnet", "--system-prompt", instructions]
        return try reply(await run(url, arguments: arguments, input: input()))
    }

    private static func run(_ url: URL, arguments: [String], input: String? = nil) async throws -> Data {
        let process = Process()
        process.executableURL = url
        process.arguments = options + arguments
        // Inherit the user's CLI authentication configuration, including alternative providers.
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        process.currentDirectoryURL = directory
        let output = Pipe()
        let source = Pipe()
        process.standardInput = source
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            do { try process.run() } catch { throw failed }
            let timeout = Task {
                try await Task.sleep(for: .seconds(input == nil ? 12 : 90))
                if process.isRunning { process.terminate() }
            }
            defer {
                timeout.cancel()
                if process.isRunning { process.terminate() }
            }
            try Task.checkCancellation()
            let writer = source.fileHandleForWriting
            defer { try? writer.close() }
            if let input {
                guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw failed }
                try writer.write(contentsOf: Data(input.utf8))
            }
            try writer.close()
            var data = Data()
            for try await byte in output.fileHandleForReading.bytes {
                guard data.count < 1_000_000 else { throw failed }
                data.append(byte)
            }
            while process.isRunning { try await Task.sleep(for: .milliseconds(20)) }
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else { throw input == nil ? signIn : failed }
            return data
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
