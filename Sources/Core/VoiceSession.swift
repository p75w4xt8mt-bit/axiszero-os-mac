import Foundation

// Voice can check a pack or dismiss the preview. Approval stays on screen.
enum PackCommand {
    case trySample, cancel, repeatGuide, unknown

    init(_ text: String) {
        var words = text.lowercased().split { $0.isWhitespace || ($0.isPunctuation && $0 != "'" && $0 != "’") }
        if words.first == "please" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        switch words.joined(separator: " ") {
        case "try sample", "try a sample", "try the sample", "run sample", "run a sample", "run the sample": self = .trySample
        case "cancel", "cancel installation": self = .cancel
        case "repeat", "repeat that", "focus blocks", "what does it do", "what's available", "what’s available": self = .repeatGuide
        default: self = .unknown
        }
    }
}

enum VoicePhase: Equatable {
    case idle, connecting, listening, transcribing, thinking, speaking
}

struct SpecialistPreview: Identifiable {
    let role: Specialist
    var heard: String?
    var mixed = false
    var id: Specialist { role }

    var announcement: String? {
        guard heard != nil else { return nil }
        return "I opened \(role.title). Review this role or choose another one on screen."
    }
}

/// On-device recognition can restart its text after a pause. Keep what it already finished.
struct MacTranscript {
    private var finished = ""
    private var current = ""

    var text: String { VoiceAPI.appending(current, to: finished) }

    mutating func add(_ heard: String, segmentEnded: Bool) {
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty else { return }
        // Some systems keep reporting the whole utterance instead of restarting.
        if !finished.isEmpty && (heard == finished || heard.hasPrefix(finished + " ")) { finished = "" }
        current = heard
        if segmentEnded {
            finished = text
            current = ""
        }
    }
}

/// Every operation gets a ticket. Stop, disable or a newer operation retires it, so late replies are dropped.
struct VoiceSession {
    private(set) var enabled = false
    private(set) var phase = VoicePhase.idle
    private(set) var message: String?
    private var ticket = 0
    private(set) var conversing = false
    static let turnLimit = 10

    static func failureMessage(_ error: Error) -> String {
        (error as? ConnectionFailure)?.errorDescription ?? VoiceFailure.message(for: error)
    }

    /// A short stop phrase takes precedence over speech captured on either side of it.
    /// Wait for a final transcript before treating a bare "stop" as a complete command.
    static func requestsStop(_ text: String, partial: Bool) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        if !partial && words == ["stop"] { return true }
        return zip(words, words.dropFirst()).contains { first, second in
            (first == "stop" && (second == "listening" || second == "conversation")) ||
                (first == "end" && second == "conversation")
        }
    }

    /// A recognizer can merge a command with nearby speech. Only offer a local preview.
    static func specialistPreview(_ text: String) throws -> SpecialistPreview? {
        if let role = Specialist(request: text) { return SpecialistPreview(role: role, heard: text) }
        let parts = text.split { ".!?;".contains($0) || $0.isNewline }
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
        guard parts.count > 1 else { return nil }
        let matches = parts.compactMap { part -> SpecialistPreview? in
            let phrase = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let role = Specialist(request: phrase) else { return nil }
            return SpecialistPreview(role: role, heard: phrase, mixed: true)
        }
        guard let first = matches.first else { return nil }
        guard matches.allSatisfy({ $0.role == first.role }) else {
            throw ConnectionFailure("I heard more than one specialist. Nothing went to chat. Choose one in Specialists.")
        }
        return first
    }

    static func question(_ text: String) throws -> String? {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard question.contains(where: { $0.isLetter || $0.isNumber }) else { throw VoiceFailure.nothingHeard }
        if requestsStop(question, partial: false) { return nil }
        guard question.utf8.count <= HiringInterview.textLimit else {
            throw ConnectionFailure("That turn was too long to send. Try a shorter question.")
        }
        return question
    }

    /// The live ticket, if anything is running.
    var current: Int? { phase == .idle ? nil : ticket }

    mutating func enable() {
        cancel()
        enabled = true
    }

    mutating func disable() {
        cancel()
        enabled = false
    }

    mutating func cancel() {
        ticket += 1
        conversing = false
        phase = .idle
        message = nil
    }

    mutating func begin(_ next: VoicePhase, conversation: Bool = false) -> Int? {
        guard enabled else { return nil }
        cancel()
        conversing = conversation
        phase = next
        return ticket
    }

    mutating func move(_ id: Int, to next: VoicePhase) -> Bool {
        guard id == ticket, phase != .idle else { return false }
        phase = next
        return true
    }

    /// True only for the live ticket, so it also gates delivery of results.
    mutating func end(_ id: Int, message: String? = nil) -> Bool {
        guard move(id, to: .idle) else { return false }
        conversing = false
        self.message = message
        return true
    }

    /// Transcription timeout. Does nothing once the ticket delivered, failed or was replaced.
    mutating func expire(_ id: Int, message: String) -> Bool {
        phase == .transcribing && end(id, message: message)
    }
}
