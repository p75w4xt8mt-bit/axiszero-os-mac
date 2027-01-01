import SwiftUI

@MainActor @Observable
final class Connections {
    let plan = ChatGPTPlan()
    let voice = AxisZeroVoice()
    var presented = false
    private(set) var mode = ModelConnection.sample
    private(set) var model = ""
    private(set) var conversation = UUID()
    @ObservationIgnored private var apiKey: String?
    @ObservationIgnored private let preferences = Preferences()
    var lastConnection = LastConnection.sample { didSet { preferences.connection = lastConnection } }
    var voicePreference = VoicePreference.off { didSet { preferences.voice = voicePreference } }

    /// The connection to offer again while offline. Offering sends nothing and reads no key.
    var reconnect: LastConnection? { mode == .sample && lastConnection != .sample ? lastConnection : nil }

    init() {
        // First Use has no connections or voice, so it remembers and restores nothing.
        #if !FIRST_USE
        lastConnection = preferences.connection
        voicePreference = preferences.voice
        // Mac voice needs no key, network or consent, and listens only after Talk. Nothing else restores at launch.
        if voicePreference == .standard { voice.enableStandard() }
        #endif
    }

    func select(_ mode: ModelConnection, model: String = "", key: String? = nil) {
        // Mac voice works without a connection, so it stays on. Pending audio is still dropped.
        if voice.isStandard { voice.discard() } else { voice.disable() }
        apiKey = key
        self.mode = mode
        self.model = model
        conversation = UUID()
    }

    func respond(_ instructions: String, _ input: String, reviewed: BrainSelection? = nil) async throws -> String {
        let current = conversation
        func checkedInput() throws -> String {
            guard current == conversation, !presented, !Task.isCancelled else { throw CancellationError() }
            guard let reviewed else { return input }
            guard reviewed.input == input else { throw BrainError.stale }
            return try reviewed.resolve()
        }
        let result: String
        // A Mac voice conversation never sends by itself. The words stay on screen for a separate send.
        if voice.isStandard && voice.conversing {
            throw ConnectionFailure("Mac voice didn’t send this. Review the words, then choose Ask to send them to \(mode.recipient).")
        }
        guard !presented, !Task.isCancelled else { throw CancellationError() }
        switch mode {
        case .sample: throw CancellationError()
        case .claude(let account):
            result = try await ClaudeCode.respond(instructions, using: account, input: checkedInput)
        case .api(let api):
            guard let apiKey else { throw ConnectionFailure.invalid }
            result = try await api.respond(key: apiKey, instructions: instructions, input: checkedInput())
        case .plan:
            let access = try await plan.access()
            guard access.model == model else { throw PlanIssue.access }
            let request = try Provider.request(token: access.token, model: model, instructions: instructions, input: checkedInput())
            result = try await Provider.send(request, plan: true)
        }
        guard current == conversation, !presented, !Task.isCancelled else { throw CancellationError() }
        return result
    }
}

struct ConnectionSheet: View {
    let connections: Connections
    private enum Page: String, CaseIterable {
        case sample = "Sample", plan = "Subscription", api = "API key", voice = "Voice"
    }
    @LocalState private var page = Page.sample
    @LocalState private var claude = false
    @LocalState private var checkedClaude: ClaudeCode.Account?
    @LocalState private var service = APIService.custom
    @LocalState private var format = APIFormat.chat
    @LocalState private var base = ""
    @LocalState private var modelID = ""
    @LocalState private var skipCheck = false
    @LocalState private var key = ""
    @AppStorage("apiService") private var savedService = APIService.custom
    @AppStorage("apiFormat") private var savedFormat = APIFormat.chat
    @AppStorage("apiBase") private var savedBase = ""
    @AppStorage("apiModel") private var savedModel = ""
    @LocalState private var consent = false
    @LocalState private var action: Task<Void, Never>?
    @LocalState private var message: String?
    @LocalState private var welcome = false
    @LocalState private var wantsEnhanced = false
    @AppStorage("explainedChatGPTPlan") private var explainedPlan = false

    private var offline: Bool { connections.mode == .sample }
    private var voiceTitle: String {
        connections.voice.enabled ? "Voice settings"
            : !offline && connections.voicePreference == .enhanced ? "Reconnect voice" : "Set up voice"
    }
    private var busy: Bool { action != nil }

    private var api: ModelAPI? {
        try? ModelAPI(service, model: modelID, base: base, format: format)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Connections").eyebrow()
                Spacer()
                PrivacyButton()
                Text(connections.mode.label).foregroundStyle(Color.sky)
            }
            #if FIRST_USE
            Text("First use · Local only").font(.title2.bold())
            note("Use fictional details. Model connections, voice and calendars are unavailable in this test.")
            #else
            Text("Bring your own model")
                .font(.system(size: 28, weight: .medium, design: .serif))
            Picker("Connection", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().disabled(busy)
            .onChange(of: page) { clearFields(); skipCheck = false }
            #endif
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch page {
                    case .sample: sample
                    case .plan: subscription
                    case .api: apiSetup
                    case .voice: voiceSetup
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(busy)
            }
            .scrollIndicators(.visible)
            if page == .api || (page == .voice && voiceChoice.wrappedValue == .enhanced) {
                keyActions.disabled(busy)
            }
            if let message {
                Text(verbatim: message).foregroundStyle(Color.sky).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    Text("Working…")
                    Spacer()
                    Button("Cancel") { action?.cancel() }.keyboardShortcut(.cancelAction)
                } else {
                    #if !FIRST_USE
                    if page != .voice {
                        Button(voiceTitle) { page = .voice }
                    }
                    #endif
                    Spacer()
                    Button(connections.voice.enabled ? "Done" : offline ? "Connect later" : "Keep using text") {
                        connections.presented = false
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20).frame(width: 600, height: 494)
        .font(.system(size: 14)).foregroundStyle(.white)
        .background(Color(red: 0.065, green: 0.075, blue: 0.17)).tint(.iris)
        .onAppear {
            service = savedService
            base = savedBase
            format = savedFormat
            modelID = savedModel
            if case .claude = connections.mode { claude = true }
            // After a relaunch, open on the last connection. It stays offline until consent and a button press.
            let last = connections.reconnect
            if last == .claude { claude = true }
            wantsEnhanced = connections.voicePreference == .enhanced
            page = switch connections.mode {
            case .sample: last == .api ? .api : last == nil ? .sample : .plan
            case .api: .api
            case .plan, .claude: .plan
            }
        }
        .onDisappear { action?.cancel(); clearFields() }
        .alert("Using ChatGPT plan", isPresented: $welcome) {
            Button("Continue") { explainedPlan = true }
        } message: {
            Text("Eligible requests use your plan or credits. Choose Manage usage beside the message field to review limits in ChatGPT settings.")
        }
    }

    private var sample: some View {
        VStack(alignment: .leading, spacing: 12) {
            Orbit().frame(height: 112).frame(maxWidth: .infinity)
            Text("No account, key or payment needed.").font(.headline)
            #if !FIRST_USE
            note("Try the fictional schedule. My tasks and hires share your workspace. Switching clears chat and turns off Enhanced voice. Saved connections stay in Keychain.")
            #endif
            Button("Try it free with sample data") {
                if !offline { connections.select(.sample) }
                connections.lastConnection = .sample
                connections.presented = false
            }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    @ViewBuilder private var subscription: some View {
        Picker("Subscription", selection: $claude) {
            Text("ChatGPT").tag(false)
            Text("Claude").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden().onChange(of: claude) { clearFields() }
        if claude { claudeSetup } else { chatGPTSetup }
    }

    @ViewBuilder private var claudeSetup: some View {
        offer(.claude)
        Text("Use Claude Code on this Mac").font(.headline)
        note("Sign in to Claude Code in Terminal with your Claude subscription. Claude Code handles sign-in and billing. Plan limits and extra usage charges may apply.")
        HStack {
            Button("Check Claude Code") {
                clearFields()
                perform {
                    let (_, account) = try await ClaudeCode.check()
                    try Task.checkCancellation()
                    checkedClaude = account
                }
            }
            Link("Install or sign in", destination: URL(string: "https://code.claude.com/docs/en/quickstart")!)
        }
        if let account = checkedClaude {
            Text(account.subscription ? "Claude subscription detected" : "Other Claude Code sign-in · Separate charges may apply")
                .foregroundStyle(Color.sky)
            sharing(account.recipient)
            Button("Use Claude Code") {
                connections.select(.claude(account), model: "Claude Sonnet")
                connections.lastConnection = .claude
                clearFields()
                message = "Claude Code is ready. Choose Keep using text or \(voiceTitle)."
            }.buttonStyle(.borderedProminent).disabled(!consent)
        } else {
            note("Check your sign-in first. No workspace content is sent during this check.")
        }
    }

    @ViewBuilder private var chatGPTSetup: some View {
        offer(.plan)
        note("AxisZero includes ChatGPT sign-in at no charge. Your plan limits and credits apply.")
        note("OpenAI handles sign-in and receives approved requests. AxisZero requests profile and email access for account selection. Tokens and account labels are saved in Mac Keychain. Disconnect removes active tokens and requests revocation.")
        sharing(ModelConnection.plan.recipient)
        HStack {
            Button("Continue with ChatGPT") { usePlan(saved: false) }
                .buttonStyle(.borderedProminent).disabled(!consent)
            Button("Use saved sign-in") { usePlan(saved: true) }.disabled(!consent)
        }
        if connections.mode == .plan {
            Text("Connected · \(connections.model)").foregroundStyle(Color.sky)
            if let label = connections.plan.accountLabel { Text(verbatim: label).textSelection(.enabled) }
        }
        Button("Disconnect ChatGPT", role: .destructive) {
            perform {
                if connections.mode == .plan { connections.select(.sample) }
                if connections.lastConnection == .plan { connections.lastConnection = .sample }
                try await connections.plan.signOut()
                message = "Disconnected ChatGPT on this Mac."
            }
        }
        note("Disconnect affects the active account. Other saved accounts and labels remain on this Mac.")
    }

    private func sharing(_ name: String) -> some View {
        Group {
            note("\(name) receives your message and up to three recent exchanges with Ask. Draft plan shares this field and any focus length. Switching clears chat.")
            Toggle("Allow Ask, Draft plan and conversations I start.", isOn: $consent)
        }
    }

    @ViewBuilder private var apiSetup: some View {
        if service == savedService { offer(.api) }
        HStack {
            Picker("Provider", selection: $service) {
                ForEach(APIService.allCases, id: \.self) { Text($0.rawValue) }
            }
            .fixedSize()
            .onChange(of: service) {
                clearFields()
                skipCheck = false
                modelID = service == savedService ? savedModel : service.defaults.model
            }
            if service == .custom {
                Picker("Format", selection: $format) {
                    ForEach(APIFormat.allCases, id: \.self) { Text($0.rawValue) }
                }.onChange(of: format) { clearFields(); skipCheck = false }
            }
        }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
            if service == .custom {
                GridRow {
                    Text("API URL")
                    TextField("API URL", text: $base, prompt: Text("https://provider.example/v1"))
                        .textContentType(.URL).onChange(of: base) { clearFields(); skipCheck = false }
                }
            }
            GridRow {
                Text("Model ID")
                TextField("Model ID", text: $modelID, prompt: Text("Model name from your provider"))
                    .onChange(of: modelID) { consent = false; message = nil }
            }
            GridRow {
                Text("API key")
                SecureField("API key", text: $key, prompt: Text("Paste your key here"))
            }
        }.textFieldStyle(.roundedBorder)
        if let api {
            Text(verbatim: "Sends to " + api.destination.absoluteString)
                .foregroundStyle(Color.sky).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        } else if service == .custom && ModelAPI.isGeminiHost(URLComponents(string: base.trimmingCharacters(in: .whitespaces))?.host ?? "") {
            note("The Gemini API is unavailable in this edition. Choose a supported service.")
        } else if service == .custom {
            note("Use an HTTPS base URL or the full /\(format.path) URL. No keys or query strings.")
        } else {
            note("Enter a valid model ID without spaces.")
        }
        if service == .custom {
            Toggle("Skip model check if this service has no model list", isOn: $skipCheck)
                .onChange(of: skipCheck) { consent = false; message = nil }
        }
        note("Ask sends your text and up to three exchanges. Draft plan shares this field and any focus length. Switching clears chat. API charges may apply.")
        Toggle("Trust this provider and save the key in Keychain.", isOn: $consent)
            .disabled(api == nil)
    }

    private var voiceChoice: Binding<VoicePreference> {
        Binding {
            let voice = connections.voice
            return voice.isStandard ? .standard : voice.enabled || wantsEnhanced ? .enhanced : .off
        } set: { choice in
            clearFields()
            wantsEnhanced = choice == .enhanced
            connections.voicePreference = connections.voicePreference.choosing(choice)
            switch choice {
            case .off: connections.voice.disable()
            case .standard: connections.voice.enableStandard()
            // No hidden fallback: Mac voice stops before a key is checked.
            case .enhanced: if connections.voice.isStandard { connections.voice.disable() }
            }
        }
    }

    @ViewBuilder private var voiceSetup: some View {
        Text("Would you like to talk?").font(.headline)
        Picker("AxisZero Voice", selection: voiceChoice) {
            Text("Off").tag(VoicePreference.off)
            Text("Standard · Mac voice").tag(VoicePreference.standard)
            Text("Enhanced · ElevenLabs").tag(VoicePreference.enhanced)
        }
        .pickerStyle(.segmented).labelsHidden().accessibilityLabel("AxisZero Voice")
        if connections.voice.enabled {
            VoiceWalkthrough(voice: connections.voice)
            Divider()
        }
        switch voiceChoice.wrappedValue {
        case .off:
            note("Typing works as usual. Nothing listens or speaks.")
        case .standard:
            note("Speech is recognised and read aloud on this Mac. No key or account. macOS asks for microphone and speech recognition access the first time you talk.")
            note("Spoken words are never sent to a model automatically. Review them, then choose Ask.")
        case .enhanced:
            enhancedSetup
        }
    }

    @ViewBuilder private var enhancedSetup: some View {
        note("ElevenLabs receives your microphone audio and the replies it reads aloud. It filters background noise, but nearby voices can still be heard. Talk lets you review text. Start conversation sends each turn automatically. Both use credits. Set a spending limit on a restricted key.")
        if offline { note("Connect a model first. Enhanced voice stays off in Sample mode.") }
        else if connections.voicePreference == .enhanced && !connections.voice.enabled {
            Text("Enhanced voice is your saved choice. Keychain stays closed until you allow audio and choose Use saved key.")
                .foregroundStyle(Color.sky).fixedSize(horizontal: false, vertical: true)
        }
        Toggle("Allow audio and replies for voice sessions I start.", isOn: $consent).disabled(offline)
        Link("Where do I find my key?", destination: URL(string: "https://elevenlabs.io/app/settings/api-keys")!)
            .foregroundStyle(Color.sky)
        SecureField("ElevenLabs API key", text: $key)
            .textFieldStyle(.roundedBorder).controlSize(.large).disabled(offline)
        note("Type keys yourself. Never say a key or password aloud.")
        note("Use your own key and a plan licensed for your use. Commercial use may require a paid ElevenLabs plan.")
        note("Check gets a listening token without recording. Success saves the key in Keychain and enables Talk.")
    }

    private var keyActions: some View {
        let voice = page == .voice
        let target = voice ? nil : api
        let provider = voice ? ProviderKey.elevenLabs : target?.credential
        let blocked = !consent || provider == nil || (voice && offline)
        return HStack {
            Button(!voice && skipCheck ? "Connect without check" : "Check key") { check(target, saved: false) }
                .buttonStyle(.borderedProminent).disabled(blocked || key.isEmpty)
            Button("Use saved key") { check(target, saved: true) }
                .disabled(blocked || !key.isEmpty)
            Spacer()
            Button("Remove key", role: .destructive) {
                guard let provider else { return }
                perform {
                    try provider.remove()
                    if voice {
                        if !connections.voice.isStandard { connections.voice.disable() }
                        if connections.voicePreference == .enhanced { connections.voicePreference = .off }
                    } else {
                        if case .api(let active) = connections.mode, active.credential == provider {
                            connections.select(.sample)
                        }
                        let saved = try? ModelAPI(savedService, model: savedModel, base: savedBase, format: savedFormat)
                        if connections.lastConnection == .api, saved?.credential == provider {
                            connections.lastConnection = .sample
                        }
                    }
                    clearFields()
                    message = "Key removed from this Mac."
                }
            }.disabled(provider == nil)
        }
    }

    @ViewBuilder private func offer(_ kind: LastConnection) -> some View {
        if connections.reconnect == kind, let steps = kind.reconnectSteps {
            Text(steps).foregroundStyle(Color.sky).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.mist).fixedSize(horizontal: false, vertical: true)
    }

    private func clearFields() {
        checkedClaude = nil
        key = ""
        consent = false
        message = nil
    }

    private func usePlan(saved: Bool) {
        perform {
            let model = if saved { try await connections.plan.access().model }
                        else { try await connections.plan.signIn() }
            try Task.checkCancellation()
            connections.select(.plan, model: model)
            connections.lastConnection = .plan
            clearFields()
            welcome = !explainedPlan
        }
    }

    private func check(_ target: ModelAPI?, saved: Bool) {
        guard consent, (page == .voice && !offline) || (page == .api && target != nil) else { return }
        let provider = target?.credential ?? .elevenLabs
        perform {
            let value = try saved ? provider.read() : key
            try Provider.validate(value)
            if let target {
                if target.service != .custom || !skipCheck { try await target.check(value) }
            } else {
                try await provider.checkVoice(value)
            }
            try Task.checkCancellation()
            if !saved { try provider.save(value) }
            clearFields()
            if let target {
                savedService = target.service
                savedBase = target.service == .custom ? target.base.absoluteString : ""
                savedFormat = target.format
                savedModel = target.model
                connections.select(.api(target), model: target.model, key: value)
                connections.lastConnection = .api
                message = skipCheck ? "Ready to try. Key and model unverified." : "Model found. Choose Ask in Today to test a reply."
            } else {
                connections.voice.enable(key: value)
                connections.voicePreference = .enhanced
                message = "ElevenLabs connected. Try the optional walkthrough above, or choose Done."
            }
        }
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        message = nil
        action = Task {
            defer { action = nil }
            do {
                try Task.checkCancellation()
                try await work()
            } catch {
                if case PlanIssue.revoke = error { message = error.localizedDescription }
                else if Task.isCancelled { message = "Cancelled. No request will be sent automatically." }
                else { message = (error as? LocalizedError)?.errorDescription ?? "Couldn’t connect. Try again or use Sample mode." }
            }
        }
    }
}

/// Optional and on demand: nothing plays or records until a button is pressed.
private struct VoiceWalkthrough: View {
    let voice: AxisZeroVoice
    @LocalState private var spoke = false
    @LocalState private var heard: String?

    private let soundCheck = "Sound check. If you can hear this, your speaker is ready."
    private let firstJob = "Close Connections and choose Specialists. You can also start a conversation "
        + "and say, Open Meeting Notes Assistant. Review the example and confirm on screen. You can always type instead."

    private let macFirstJob = "Close Connections and choose Talk. Say, Open Meeting Notes Assistant, "
        + "then press Done talking and choose Ask. You can always type instead."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Optional walkthrough").font(.headline).accessibilityAddTraits(.isHeader)
            step("1. Speaker check", soundCheck, button: "Play sound check")
            VStack(alignment: .leading, spacing: 4) {
                Text("2. Microphone check").fontWeight(.medium)
                Text("Say any short sentence. It appears here and is not sent to your model.")
                    .foregroundStyle(Color.mist)
                GuidedDictation(voice: voice, label: "microphone test") { heard = $0 }
                if let heard { Text(verbatim: "Heard: " + heard).textSelection(.enabled) }
            }
            step("3. Your first job", voice.isStandard ? macFirstJob : firstJob, button: "Hear guidance")
            if spoke && voice.phase != .idle {
                Button("Stop playback", systemImage: "stop.fill", action: voice.stop)
                    .keyboardShortcut(".", modifiers: .command)
            } else if spoke, let message = voice.message {
                Text(message).foregroundStyle(Color.sky)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: voice.phase) { _, phase in
            if phase == .listening { spoke = false }
        }
        .onDisappear { voice.stop() }
    }

    private func step(_ title: String, _ text: String, button: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.medium)
            Text(text).foregroundStyle(Color.mist)
            Button(button, systemImage: "speaker.wave.2") {
                spoke = true
                voice.speak(text, allowReplay: false)
            }
            .disabled(voice.phase != .idle)
            .accessibilityHint(voice.isStandard ? "Reads the text above aloud on this Mac" : "Reads the text above aloud. Uses ElevenLabs credits.")
        }
    }
}
