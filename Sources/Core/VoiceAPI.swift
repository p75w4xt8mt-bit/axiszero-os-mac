import Foundation

enum VoiceFailure: Error, Equatable {
    case microphoneDenied, microphoneUnavailable, inactive, nothingHeard
    case status(Int)
    case server(String)

    static func message(for error: Error) -> String {
        switch error as? VoiceFailure {
        case .microphoneDenied:
            "Microphone access is off. Allow it in System Settings, Privacy & Security, Microphone, or type instead."
        case .microphoneUnavailable: "No microphone is available. Type instead."
        case .inactive: "Return to AxisZero OS and start voice again."
        case .nothingHeard: "Nothing was heard. Try again or type."
        case .status(401), .server("auth_error"): "ElevenLabs rejected the key. Check it, or type instead."
        case .status(403): "This key is not allowed to do that. Check its permissions, or type instead."
        case .status(429), .server("quota_exceeded"), .server("rate_limited"):
            "ElevenLabs limit or credits reached. Type instead."
        case .server("insufficient_audio_activity"), .server("commit_throttled"):
            "Too little speech was heard. Try again or type."
        case .server("unaccepted_terms"): "Accept the ElevenLabs speech terms in your account, or type instead."
        default: "Voice couldn’t connect. Your text is safe. Try again or type."
        }
    }
}

enum VoiceEvent: Equatable {
    case started, ignored, stopRequested
    case transcript(String)
    case failure(String)

    private static let errors: Set = [
        "error", "auth_error", "quota_exceeded", "commit_throttled", "unaccepted_terms", "rate_limited",
        "queue_overflow", "resource_exhausted", "session_time_limit_exceeded", "input_error",
        "invalid_request", "chunk_size_exceeded", "insufficient_audio_activity", "transcriber_error",
    ]

    init(_ json: String, conversation: Bool = false) {
        struct Wire: Decodable {
            let message_type: String
            let text: String?
        }
        guard let wire = try? JSONDecoder().decode(Wire.self, from: Data(json.utf8)) else {
            self = .ignored
            return
        }
        switch wire.message_type {
        case "session_started": self = .started
        case "partial_transcript" where conversation && VoiceSession.requestsStop(wire.text ?? "", partial: true):
            self = .stopRequested
        case "committed_transcript": self = .transcript(wire.text ?? "")
        case let type where Self.errors.contains(type): self = .failure(type)
        default: self = .ignored
        }
    }
}

enum VoiceAPI {
    static let sampleRate = 16_000
    static let speechLimit = 2_500
    private static let voice = "JBFqnCBsd6RMkjVDRZzb" // Voice used in ElevenLabs' API examples.

    private static func post(_ path: String, key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/\(path)")!)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        request.timeoutInterval = 20
        return request
    }

    static func listenURL(token: String, conversation: Bool = false, guidingPack: Bool = false) -> URL {
        var parts = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
        parts.queryItems = [
            URLQueryItem(name: "model_id", value: "scribe_v2_realtime"),
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "audio_format", value: "pcm_16000"),
            URLQueryItem(name: "filter_background_audio", value: "true"),
            URLQueryItem(name: "commit_strategy", value: conversation ? "vad" : "manual"),
        ]
        if conversation {
            parts.queryItems?.append(URLQueryItem(name: "vad_threshold", value: "0.35"))
            parts.queryItems?.append(URLQueryItem(name: "vad_silence_threshold_secs", value: "1.2"))
            if guidingPack { parts.queryItems?.append(URLQueryItem(name: "language_code", value: "en")) }
        }
        return parts.url!
    }

    static func audioMessage(_ pcm: Data, commit: Bool) -> String {
        // Base64 needs no JSON escaping.
        #"{"message_type":"input_audio_chunk","audio_base_64":"\#(pcm.base64EncodedString())","commit":\#(commit),"sample_rate":\#(sampleRate)}"#
    }

    static func speechRequest(_ text: String, key: String) throws -> URLRequest {
        var request = post("text-to-speech/\(voice)/stream?output_format=mp3_44100_128", key: key)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["text": String(text.prefix(speechLimit)), "model_id": "eleven_flash_v2_5"])
        return request
    }

    /// Speech adds to what was typed; it never replaces it.
    static func appending(_ heard: String, to text: String) -> String {
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        if heard.isEmpty { return text }
        if text.isEmpty { return heard }
        return text + (text.last!.isWhitespace ? "" : " ") + heard
    }
}
