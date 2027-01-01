import Foundation

enum DailyRoutine: String, Identifiable {
    case morning, evening
    var id: String { rawValue }
}

extension DailyRoutine {
    /// The whole typed or spoken request must be a routine command. Anything added to it is left for Agent HR.
    init?(request: String) {
        var words = request.lowercased().split { $0.isWhitespace || ($0.isPunctuation && $0 != "'" && $0 != "’") }
        if words.first == "please" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        switch words.joined(separator: " ") {
        case "brief me", "brief me on my day", "brief me on today", "morning briefing", "my morning briefing",
             "start my morning briefing", "open my morning briefing", "give me my morning briefing",
             "find time for the first task", "find time for my first task":
            self = .morning
        case "review my day", "review today", "evening review", "my evening review",
             "review my day and leave it open", "review my day and leave the evening review open",
             "start my evening review", "open my evening review", "start the evening review":
            self = .evening
        default: return nil
        }
    }

    /// Counts only, because this text may leave the Mac for speech. No titles, times, notes or priorities.
    func summary(day: PersonalDay, at date: Date) -> String {
        let open = day.unfinished(at: date)
        let overdue = open.filter { $0.isOverdue(at: date) }.count
        func tasks(_ count: Int, _ kind: String) -> String { "\(count) \(kind) \(count == 1 ? "task" : "tasks")" }
        switch self {
        case .morning:
            return "You have \(tasks(open.count, "open")), \(overdue) overdue. Details are on your screen."
        case .evening:
            return "You have \(tasks(day.completed(on: date).count, "completed")) today, "
                + "\(tasks(open.count, "open")), \(overdue) overdue. Nothing changes until you confirm on screen."
        }
    }
}
