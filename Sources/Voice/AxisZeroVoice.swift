import AppKit
import AVFoundation
import Observation
import Speech

@MainActor @Observable
final class AxisZeroVoice {
    private var session = VoiceSession()
    private enum Clip { case audio(Data), local(String) }
    private var lastClip: Clip?
    private var standard = false
    private(set) var inputProblem: String?
    private(set) var guidingPack = false
    private(set) var requestingPermission = false
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var watchdog: Task<Void, Error>?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var utterance: MacUtterance?

    /// No cache, cookies or redirects. Use it for the key check too.
    static let network = Provider.session()

    init() {}

    var enabled: Bool { session.enabled }
    /// Mac voice is on. A transcript it produced must never reach a model without a separate send.
    var isStandard: Bool { enabled && standard }
    var phase: VoicePhase { session.phase }
    var message: String? { session.message }
    var conversing: Bool { session.conversing }
    var canRepeat: Bool { enabled && lastClip != nil }

    func enable(key: String) {
        disable()
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        self.key = key
        session.enable()
        refreshInputStatus()
    }

    /// Standard voice: Apple speech on this Mac. No key, no network. Never starts listening by itself.
    func enableStandard() {
        disable()
        standard = true
        session.enable()
        refreshInputStatus()
    }

    /// Check without prompting. Typing and playback remain available.
    func refreshInputStatus() {
        guard enabled else { return }
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        if mic != .authorized && mic != .notDetermined {
            inputProblem = VoiceFailure.message(for: VoiceFailure.microphoneDenied)
        } else if isStandard {
            do {
                _ = try MacSpeech.recognizer()
                inputProblem = nil
            } catch {
                inputProblem = VoiceSession.failureMessage(error)
            }
        } else {
            inputProblem = nil
        }
    }

    func disable() {
        discard()
        session.disable()
        inputProblem = nil
        standard = false
        key = ""
    }

    /// Stops everything and forgets the replayable clip.
    func discard() {
        stop()
        lastClip = nil
    }

    /// Cancels listening, pending requests and playback.
    func stop() {
        guidingPack = false
        session.cancel()
        release()
    }

    private func release() {
        watchdog?.cancel()
        watchdog = nil
        task?.cancel()
        task = nil
        microphone?.stop()
        microphone = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        player?.stop()
        player = nil
        utterance?.stop()
        utterance = nil
    }

    /// Interrupts anything in progress. `deliver` runs at most once, only if nothing cancelled this attempt.
    func talk(deliver: @escaping @MainActor (String) -> Void) {
        stop()
        guard let id = session.begin(.connecting) else { return }
        task = Task {
            do {
                let text = try await listen(id)
                if session.end(id), let text { deliver(text) }
            } catch {
                _ = session.end(id, message: VoiceSession.failureMessage(error))
            }
        }
    }

    func enterPackGuide() {
        if conversing && phase == .thinking { guidingPack = true }
    }

    /// A single ticket covers the entire conversation, including the wait for the model.
    func converse(packIntroduction: String? = nil,
                  answer: @escaping @MainActor (String) async throws -> (reply: String, pause: Bool)) {
        guard enabled, phase == .idle, NSApp.isActive else { return }
        guard let id = session.begin(.connecting, conversation: true) else { return }
        guidingPack = packIntroduction != nil
        task = Task {
            var ending = "Conversation ended."
            var awaitingApproval = false
            defer {
                if session.end(id, message: ending) {
                    guidingPack = awaitingApproval
                    release()
                }
            }
            do {
                if let packIntroduction { try await say(packIntroduction, id: id) }
                for turn in 1...VoiceSession.turnLimit {
                    guard let text = try await listen(id) else { return }
                    try check(id, .thinking)
                    guard let question = try VoiceSession.question(text) else { return }
                    let result = try await answer(question)
                    try await say(result.reply, id: id)
                    if result.pause {
                        awaitingApproval = guidingPack
                        if awaitingApproval { ending = "Microphone off. Review the result below." }
                        return
                    }
                    if turn == VoiceSession.turnLimit { ending = "Turn limit reached. Start another conversation when ready." }
                }
            } catch {
                ending = VoiceSession.failureMessage(error)
            }
        }
    }

    private func say(_ text: String, id: Int) async throws {
        try check(id, .connecting)
        lastClip = nil
        if standard { return try await speakLocally(text, id: id) }
        let audio = try await fetch(VoiceAPI.speechRequest(text, key: key))
        try await playClip(audio, id: id)
    }

    func finishTalking() {
        guard !conversing, phase == .listening, let id = session.current else { return }
        _ = session.move(id, to: .transcribing)
        microphone?.stop()
        microphone = nil
        // Independent of the sender and receiver, so a hung socket call cannot hold the session.
        watchdog = Task {
            try await Task.sleep(for: .seconds(10))
            if session.expire(id, message: "No transcript came back. Try again or type.") { release() }
        }
    }

    func speak(_ text: String, awaitingApproval: Bool = false, allowReplay: Bool = true) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard enabled, !text.isEmpty else { return }
        lastClip = nil
        play(awaitingApproval: awaitingApproval) { id in
            if self.standard { return try await self.speakLocally(text, id: id, allowReplay: allowReplay) }
            // shortcut: the whole reply downloads before playback; schedule PCM chunks if replies get long.
            let audio = try await self.fetch(VoiceAPI.speechRequest(text, key: self.key))
            try await self.playClip(audio, id: id, allowReplay: allowReplay)
        }
    }

    /// Replays the last clip held in memory. It never downloads, so it costs no credits.
    func repeatLast() {
        switch lastClip {
        case .audio(let audio): play(awaitingApproval: guidingPack) { try await self.playClip(audio, id: $0) }
        case .local(let text): play(awaitingApproval: guidingPack) { try await self.speakLocally(text, id: $0) }
        case nil: break
        }
    }

    private func play(awaitingApproval: Bool, _ output: @escaping @MainActor (Int) async throws -> Void) {
        stop()
        guard let id = session.begin(.connecting) else { return }
        guidingPack = awaitingApproval
        task = Task {
            do {
                try check(id, .connecting)
                try await output(id)
                _ = session.end(id)
            } catch {
                if session.end(id, message: VoiceSession.failureMessage(error)) { guidingPack = false }
            }
        }
    }

    private func speakLocally(_ text: String, id: Int, allowReplay: Bool = true) async throws {
        try check(id, .speaking)
        let utterance = MacUtterance()
        self.utterance = utterance
        if allowReplay { lastClip = .local(text) }
        await utterance.speak(text)
        try Task.checkCancellation()
        self.utterance = nil
    }

    private func playClip(_ audio: Data, id: Int, allowReplay: Bool = true) async throws {
        try check(id, .speaking)
        let player = try AVAudioPlayer(data: audio)
        self.player = player
        guard player.play() else { throw VoiceFailure.server("playback") }
        if allowReplay { lastClip = .audio(audio) }
        while player.isPlaying { try await Task.sleep(for: .milliseconds(100)) }
        self.player = nil
    }

    private func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await Self.network.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw VoiceFailure.status(status) }
        return data
    }

    private func check(_ id: Int, _ next: VoicePhase) throws {
        if conversing && !NSApp.isActive { throw VoiceFailure.inactive }
        guard !Task.isCancelled, session.move(id, to: next) else { throw CancellationError() }
    }

    private func listen(_ id: Int) async throws -> String? {
        if standard { return try await listenOnMac(id) }
        try await readyMicrophone(id)
        return try await listenOnline(id)
    }

    private func readyMicrophone(_ id: Int) async throws {
        // Asking without the plist string would kill the process.
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
            throw VoiceFailure.microphoneUnavailable
        }
        try check(id, .connecting)
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            // The macOS permission sheet temporarily takes focus before capture has begun.
            requestingPermission = true
            defer { requestingPermission = false }
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceFailure.microphoneDenied }
            if !NSApp.isActive { try await Task.sleep(for: .milliseconds(300)) }
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw VoiceFailure.microphoneDenied }
        guard NSApp.isActive else { throw VoiceFailure.inactive }
        try check(id, .connecting)
    }

    private func listenOnMac(_ id: Int) async throws -> String? {
        let automatic = conversing
        let recognizer = try MacSpeech.recognizer(english: guidingPack)
        try await readyMicrophone(id)
        var asked = false
        defer { if asked { requestingPermission = false } }
        try await MacSpeech.authorize { asked = true; requestingPermission = true }
        if asked && !NSApp.isActive { try await Task.sleep(for: .milliseconds(300)) }
        try check(id, .connecting)
        guard NSApp.isActive else { throw VoiceFailure.inactive }

        let request = SFSpeechAudioBufferRecognitionRequest()
        if automatic && !guidingPack {
            request.contextualStrings = Specialist.allCases.flatMap { ["Hire my \($0.title)", "Open \($0.title)"] }
        }
        let recognition = MacSpeech.start(recognizer, request)
        defer { recognition.task.cancel() }
        let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
        let microphone = try Microphone(continuation)
        self.microphone = microphone
        defer {
            microphone.stop()
            if self.microphone === microphone { self.microphone = nil }
        }
        if !automatic { try check(id, .listening) }
        let limit = listenLimit(id, automatic: automatic)
        defer { limit.cancel() }
        let sender = Task {
            for await chunk in chunks {
                if Task.isCancelled { return }
                // An initialized engine may still be waiting for its first audio buffer.
                if automatic && phase == .connecting {
                    do { try check(id, .listening) } catch { return recognition.task.cancel() }
                }
                if let buffer = MacSpeech.buffer(chunk) { request.append(buffer) }
            }
            request.endAudio()
        }
        defer { sender.cancel() }

        var transcript = MacTranscript()
        var pause: Task<Void, Error>?
        defer { pause?.cancel() }
        do {
            for try await heard in recognition.results {
                let before = transcript.text
                transcript.add(heard.text, segmentEnded: heard.segmentEnded)
                if automatic && VoiceSession.requestsStop(heard.text, partial: true) { return nil }
                if heard.final { break }
                // Conversation turns end after a short pause, as with Enhanced voice.
                if automatic && transcript.text != before {
                    pause?.cancel()
                    pause = Task {
                        try await Task.sleep(for: .milliseconds(1_200))
                        microphone.stop()
                    }
                }
            }
        } catch {
            try Task.checkCancellation()
            // Never deliver a partial sentence after a failure.
            if transcript.text.isEmpty { throw VoiceFailure.nothingHeard }
            throw ConnectionFailure("Mac speech recognition stopped. Try again or type.")
        }
        try Task.checkCancellation()
        guard !transcript.text.isEmpty else { throw VoiceFailure.nothingHeard }
        return transcript.text
    }

    private func listenLimit(_ id: Int, automatic: Bool) -> Task<Void, Error> {
        Task {
            try await Task.sleep(for: .seconds(30))
            guard session.current == id else { return }
            if automatic {
                // Do not submit a partial sentence on timeout.
                if session.end(id, message: "No complete question in 30 seconds. Conversation ended.") {
                    guidingPack = false
                    release()
                }
            } else { finishTalking() }
        }
    }

    private func listenOnline(_ id: Int) async throws -> String? {
        let automatic = conversing
        struct Token: Decodable { let token: String }
        let token = try JSONDecoder().decode(Token.self, from: await fetch(ProviderKey.elevenLabs.checkRequest(key))).token
        try check(id, .connecting)

        try Provider.validate(token)
        let url = VoiceAPI.listenURL(token: token, conversation: automatic, guidingPack: guidingPack)
        let socket = Self.network.webSocketTask(with: url)
        self.socket = socket
        defer {
            socket.cancel(with: .goingAway, reason: nil)
            if self.socket === socket { self.socket = nil }
        }
        socket.resume()
        let deadline = Task {
            try await Task.sleep(for: .seconds(15))
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer { deadline.cancel() }
        while try await event(socket) != .started {}
        deadline.cancel()
        try check(id, .connecting)
        guard NSApp.isActive else { throw VoiceFailure.inactive }

        let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
        let microphone = try Microphone(continuation)
        self.microphone = microphone
        defer {
            microphone.stop()
            if self.microphone === microphone { self.microphone = nil }
        }
        if !automatic { try check(id, .listening) }

        // Stay under the server's automatic commit (about 36 s), so one commit means one transcript.
        let limit = listenLimit(id, automatic: automatic)
        defer { limit.cancel() }
        let sender = Task {
            do {
                // Commit with the final PCM chunk instead of an empty audio message.
                var last: Data?
                for await chunk in chunks {
                    try Task.checkCancellation()
                    if automatic {
                        // An initialized engine may still be waiting for its first audio buffer.
                        if phase == .connecting { try check(id, .listening) }
                        try await socket.send(.string(VoiceAPI.audioMessage(chunk, commit: false)))
                        continue
                    }
                    if let last { try await socket.send(.string(VoiceAPI.audioMessage(last, commit: false))) }
                    last = chunk
                }
                try Task.checkCancellation()
                guard !automatic else { return }
                guard let last else { throw VoiceFailure.nothingHeard }
                try await socket.send(.string(VoiceAPI.audioMessage(last, commit: true)))
            } catch {
                socket.cancel(with: .goingAway, reason: nil)
            }
        }
        defer { sender.cancel() }

        while true {
            switch try await event(socket) {
            case .stopRequested: return nil
            case .transcript(let text):
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw VoiceFailure.nothingHeard }
                return text
            default: continue
            }
        }
    }

    private func event(_ socket: URLSessionWebSocketTask) async throws -> VoiceEvent {
        guard case .string(let json) = try await socket.receive() else { return .ignored }
        let event = VoiceEvent(json, conversation: conversing)
        if case .failure(let type) = event { throw VoiceFailure.server(type) }
        return event
    }
}
