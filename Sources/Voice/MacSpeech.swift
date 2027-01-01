@preconcurrency import AVFoundation
import Speech

/// Apple speech on this Mac. Recognition is always on-device; there is no cloud fallback.
/// Deliberately not main-actor isolated: Speech calls back on its own queues.
enum MacSpeech {
    struct Heard: Sendable {
        let text: String
        let segmentEnded: Bool
        let final: Bool
    }

    static func recognizer(english: Bool = false) throws -> SFSpeechRecognizer {
        let status = SFSpeechRecognizer.authorizationStatus()
        guard status == .authorized || status == .notDetermined else { throw speechDenied }
        guard let recognizer = SFSpeechRecognizer(locale: english ? Locale(identifier: "en-US") : .current),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            throw ConnectionFailure("This Mac can’t recognise your language on-device. Type instead. Read-aloud still works.")
        }
        return recognizer
    }

    /// Asks only when called from a listening request.
    static func authorize(asking: @MainActor () -> Void) async throws {
        var status = SFSpeechRecognizer.authorizationStatus()
        if status == .notDetermined {
            // Asking without the plist string would kill the process.
            guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
                throw ConnectionFailure("Speech recognition isn’t available in this build. Type instead.")
            }
            await asking()
            status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
        }
        guard status == .authorized else { throw speechDenied }
    }

    private static let speechDenied = ConnectionFailure("Speech recognition is off. Allow it in System Settings, Privacy & Security, Speech Recognition, or type instead.")

    static func start(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest)
        -> (task: SFSpeechRecognitionTask, results: AsyncThrowingStream<Heard, Error>) {
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        let (results, continuation) = AsyncThrowingStream.makeStream(of: Heard.self)
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                continuation.yield(Heard(text: result.bestTranscription.formattedString,
                                         segmentEnded: result.speechRecognitionMetadata != nil, final: result.isFinal))
                if result.isFinal { continuation.finish() }
            }
            if let error { continuation.finish(throwing: error) }
        }
        return (task, results)
    }

    /// Wraps the microphone's 16 kHz mono PCM for the recognizer.
    static func buffer(_ data: Data) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(data.count / 2)
        guard frames > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(VoiceAPI.sampleRate),
                                         channels: 1, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.int16ChannelData else { return nil }
        data.withUnsafeBytes { UnsafeMutableRawPointer(samples[0]).copyMemory(from: $0.baseAddress!, byteCount: Int(frames) * 2) }
        buffer.frameLength = frames
        return buffer
    }
}

/// One utterance with an installed system voice.
final class MacUtterance: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let synthesizer = AVSpeechSynthesizer()
    private let (finished, continuation) = AsyncStream.makeStream(of: Void.self)

    func speak(_ text: String) async {
        synthesizer.delegate = self
        synthesizer.speak(AVSpeechUtterance(string: text))
        for await _ in finished {}
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        continuation.finish()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        continuation.finish()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        continuation.finish()
    }
}
