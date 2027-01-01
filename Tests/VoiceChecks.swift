import Foundation

func checkVoice() {
    // Disabled voice never starts.
    var session = VoiceSession()
    precondition(session.begin(.connecting) == nil && session.current == nil)

    // Denial: back to idle with a text fallback, and the same ticket can't deliver afterwards.
    session.enable()
    let denied = session.begin(.connecting)!
    precondition(session.end(denied, message: VoiceFailure.message(for: VoiceFailure.microphoneDenied)))
    precondition(session.phase == .idle && session.message!.contains("type"))
    precondition(!session.end(denied) && !session.move(denied, to: .listening))

    // Interruption: a newer operation retires the older one, including its errors.
    let speaking = session.begin(.speaking)!
    let talking = session.begin(.connecting)!
    precondition(!session.end(speaking, message: "late failure") && session.message == nil)
    precondition(session.move(talking, to: .listening) && session.move(talking, to: .transcribing))

    // Late delivery after stop, disable or re-enable is refused.
    session.cancel()
    precondition(session.phase == .idle && !session.end(talking))
    let disabled = session.begin(.transcribing)!
    session.disable()
    precondition(!session.enabled && !session.end(disabled))
    session.enable()
    precondition(!session.end(disabled))

    // Timeout: ends only a ticket still transcribing, and then refuses its late transcript.
    let slow = session.begin(.listening)!
    precondition(!session.expire(slow, message: "timeout"))
    precondition(session.move(slow, to: .transcribing) && session.expire(slow, message: "timeout"))
    precondition(session.message == "timeout" && !session.end(slow) && !session.expire(slow, message: "again"))
    let replaced = session.begin(.transcribing)!
    _ = session.begin(.connecting)
    precondition(!session.expire(replaced, message: "stale") && session.message == nil)

    // The full listen/answer/play cycle shares a ticket. Cancel must also win during a model call.
    let round = session.begin(.connecting, conversation: true)!
    for phase in [VoicePhase.listening, .thinking, .connecting, .speaking, .connecting, .listening, .thinking] {
        precondition(session.move(round, to: phase) && session.conversing)
    }
    session.cancel()
    let manual = session.begin(.listening)!
    precondition(!session.conversing && !session.move(round, to: .speaking))
    precondition(!session.end(round) && session.current == manual)
    let failed = session.begin(.connecting, conversation: true)!
    precondition(session.end(failed, message: "offline") && !session.conversing && session.phase == .idle)
    for command in ["Stop.", "STOP LISTENING!", "End conversation", "Stop conversation.",
                    "News bulletin. Stop listening. Back to the show.", "Please stop, LISTENING!", "End conversation now"] {
        let question = try! VoiceSession.question(command)
        precondition(question == nil)
    }
    for normal in ["Nonstop listening is tiring.", "Stop listeners from joining.", "Weekend conversation"] {
        let accepted = try! VoiceSession.question(normal)
        precondition(accepted == normal)
    }
    let question = try! VoiceSession.question("  Stop my meeting at noon. ")
    precondition(question == "Stop my meeting at noon.")
    for mixed in ["I need some help with meeting notes. Next on the news.",
                  "Some nearby speech! Can you help me with my meeting notes?",
                  "Meeting notes. Meeting notes."] {
        let match = try! VoiceSession.specialistPreview(mixed)
        precondition(match?.role == .notes && match?.mixed == true)
        precondition(match?.announcement?.contains("Meeting Notes Assistant") == true)
        precondition(match?.heard?.lowercased().contains("speech") == false)
    }
    for role in Specialist.allCases {
        let words = "Hire my \(role.title)."
        let preview = try! VoiceSession.specialistPreview(words)
        precondition(preview?.role == role && preview?.heard == words && preview?.mixed == false)
        precondition(preview?.announcement?.contains(role.title) == true)
        precondition(SpecialistPreview(role: role).announcement == nil)
    }
    precondition(try! VoiceSession.specialistPreview("I need some help with meeting notes.")?.role == .notes)
    precondition(try! VoiceSession.specialistPreview("Compare these prices. What costs more?") == nil)
    precondition(try! VoiceSession.specialistPreview("Do not hire an email assistant. Keep typing.") == nil)
    do {
        _ = try VoiceSession.specialistPreview("Hire an email assistant. Hire a research assistant.")
        preconditionFailure("Conflicting spoken roles should stop before chat.")
    } catch is ConnectionFailure {} catch { preconditionFailure("Unexpected voice routing error.") }
    precondition(try! VoiceSession.question("Meeting notes. Stop listening.") == nil)
    for invalid in ["", " ... ", String(repeating: "a", count: HiringInterview.textLimit + 1)] {
        do { _ = try VoiceSession.question(invalid); fatalError("Invalid speech was accepted") }
        catch {}
    }

    // Server messages: only committed text is delivered.
    precondition(VoiceEvent(#"{"message_type":"session_started"}"#) == .started)
    precondition(VoiceEvent(#"{"message_type":"partial_transcript","text":"pl"}"#) == .ignored)
    let mixed = #"{"message_type":"partial_transcript","text":"Sports news! Stop listening. Next story"}"#
    precondition(VoiceEvent(mixed, conversation: true) == .stopRequested)
    precondition(VoiceEvent(mixed) == .ignored)
    precondition(VoiceEvent(#"{"message_type":"partial_transcript","text":"stop"}"#, conversation: true) == .ignored)
    precondition(VoiceEvent(#"{"message_type":"committed_transcript","text":"plan"}"#) == .transcript("plan"))
    precondition(VoiceEvent(#"{"message_type":"quota_exceeded","error":"x"}"#) == .failure("quota_exceeded"))
    precondition(VoiceEvent("junk") == .ignored)

    // The key stays in a header; the socket URL carries only the single-use token.
    let token = try! ProviderKey.elevenLabs.checkRequest("fake-key")
    precondition(token.httpMethod == "POST" && token.value(forHTTPHeaderField: "xi-api-key") == "fake-key")
    precondition(!token.url!.absoluteString.contains("fake-key"))
    let listen = VoiceAPI.listenURL(token: "fake-token").absoluteString
    precondition(listen.hasPrefix("wss://api.elevenlabs.io/") && listen.contains("token=fake-token"))
    let handsFree = VoiceAPI.listenURL(token: "test-token", conversation: true)
    precondition(listen.contains("filter_background_audio=true") && listen.contains("commit_strategy=manual"))
    precondition(!listen.contains("vad_silence_threshold_secs"))
    let options = URLComponents(url: handsFree, resolvingAgainstBaseURL: false)!.queryItems!
    let guide = VoiceAPI.listenURL(token: "test-token", conversation: true, guidingPack: true)
    precondition(!listen.contains("language_code") && !handsFree.absoluteString.contains("language_code"))
    precondition(guide.absoluteString == handsFree.absoluteString + "&language_code=en")
    precondition(options.contains(URLQueryItem(name: "filter_background_audio", value: "true")))
    precondition(options.contains(URLQueryItem(name: "commit_strategy", value: "vad")))
    precondition(options.contains(URLQueryItem(name: "vad_threshold", value: "0.35")))
    precondition(options.contains(URLQueryItem(name: "vad_silence_threshold_secs", value: "1.2")))
    print("Filtered dictation, conversation turns, stop commands and cancelled responses passed")
    let commit = try! JSONSerialization.jsonObject(with: Data(VoiceAPI.audioMessage(Data([1, 2]), commit: true).utf8)) as! [String: Any]
    precondition(commit["commit"] as? Bool == true && commit["audio_base_64"] as? String == "AQI=")
    let speech = try! VoiceAPI.speechRequest(String(repeating: "a", count: 9_000), key: "fake-key")
    let body = try! JSONDecoder().decode([String: String].self, from: speech.httpBody!)
    precondition(body["text"]!.count == VoiceAPI.speechLimit)

    // Speech never overwrites typed text.
    precondition(VoiceAPI.appending(" today ", to: "Plan") == "Plan today")
    precondition(VoiceAPI.appending("  ", to: "Plan") == "Plan")
    precondition(VoiceAPI.appending("Plan", to: "") == "Plan")
    let transcript = VoiceAPI.appending("my morning", to: "Plan")
    assert(SampleHiringReply(request: transcript) == .dailyPlanner)
    assert(HiringInterview().input(for: transcript) == HiringInterview().input(for: Sample.request))
    assert(HiringDecision.approve(.guide).applying(to: Workspace()) == nil)
    print("Voice denial, interruption, late delivery and cancellation checks passed")

    let heard = VoiceEvent(#"{"message_type":"committed_transcript","text":"Install a pack."}"#, conversation: true)
    guard case .transcript(let command) = heard else { fatalError("Lost voice command") }
    precondition(SampleHiringReply(request: command) == .packLibrary)
    precondition(PackCommand("Try the sample.") == .trySample && PackCommand(" RUN SAMPLE! ") == .trySample)
    for phrase in ["Try, sample.", "TRY  SAMPLE", "Try a sample.", "Try sample, please.", "Please run the sample."] {
        let payload = try! JSONEncoder().encode(["message_type": "committed_transcript", "text": phrase])
        guard case .transcript(let text) = VoiceEvent(String(decoding: payload, as: UTF8.self), conversation: true),
              let question = try! VoiceSession.question(text) else { fatalError("Lost pack command") }
        precondition(PackCommand(question) == .trySample, "Missed command: \(phrase)")
    }
    precondition(PackCommand("What does it do?") == .repeatGuide)
    precondition(PackCommand("Cancel.") == .cancel && PackCommand("Repeat that") == .repeatGuide)
    for phrase in ["approve", "Install pack", "Confirm again", "Try sample and install", "Yes", "Don’t cancel",
                   "Don't try sample", "Try sample. Cancel.", "Try sample, please install", "Yesterday I said try sample"] {
        precondition(PackCommand(phrase) == .unknown)
    }
    print("Spoken pack commands allow sample, repeat and cancel only")
}
