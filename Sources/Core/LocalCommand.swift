import Foundation

/// The same local previews handle typed requests and speech, before any model routing.
enum LocalCommand: Hashable, Identifiable {
    case guide, capture(String), dump(String), remember(String), search(String), forget(String)
    var id: Self { self }

    #if !FIRST_USE
    static func quickCapture(in workspace: Workspace, current: LocalCommand?, voice: VoicePhase, blocked: Bool) -> Self? {
        guard workspace.setupComplete, current == nil, voice == .idle, !blocked else { return nil }
        return .capture("")
    }
    #endif

    init?(_ message: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let command = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".?!"))
        switch command {
        case "help", "what can i do", "what can you do", "walk me through setup": self = .guide
        case "brain", "open brain", "what do you remember", "what do you remember about me": self = .search("")
        case "forget that note", "forget a note": self = .forget("")
        default:
            for (prefix, action) in [
                ("add a task to", Self.capture), ("add task to", Self.capture),
                ("add a task", Self.capture), ("add task", Self.capture),
                ("brain dump", Self.dump), ("open brain dump", Self.dump),
                ("remember that", Self.remember), ("remember", Self.remember),
                ("save a note", Self.remember), ("find notes about", Self.search),
                ("find notes", Self.search), ("forget", Self.forget)
            ] {
                guard command == prefix || command.hasPrefix(prefix + " ") || command.hasPrefix(prefix + ":") else { continue }
                let value = text.dropFirst(prefix.count).drop(while: { $0.isWhitespace || $0 == ":" })
                self = action(command == prefix ? "" : String(value))
                return
            }
            return nil
        }
    }
}

extension DayTask {
    /// Recognize a single trailing day and optional explicit clock. Leave uncertain dates editable.
    static func capture(_ input: String) -> DayTask {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = DayTask(title: text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return draft }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count == 1, let match = matches.first, let date = match.date,
              let range = Range(match.range, in: text), text[range.upperBound...].allSatisfy({ ".!?".contains($0) })
        else { return draft }
        let phrase = text[range].lowercased().replacingOccurrences(of: ".", with: "")
        guard let parts = phrase.wholeMatch(of: #/(?:today|tomorrow|(?:next )?(?:mon|tues|wednes|thurs|fri|satur|sun)day)(?: (?:at )?((?:1[0-2]|0?[1-9])(?::[0-5]\d)? ?(?:am|pm)|noon|midnight))?/#)
        else { return draft }
        var title = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        let deadline = title.lowercased().hasSuffix(" by") || title.lowercased().hasSuffix(" due")
        if let suffix = [" due", " by", " on"].first(where: { title.lowercased().hasSuffix($0) }) {
            title.removeLast(suffix.count)
        }
        guard !title.isEmpty else { return draft }
        draft.title = title
        draft.planned = TaskDay(date)
        if deadline || parts.1 != nil { draft.due = TaskDay(date) }
        if parts.1 != nil { draft.dueMinute = TaskDay.minute(at: date) }
        return draft
    }
}
