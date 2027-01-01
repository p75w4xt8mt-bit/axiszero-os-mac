import Foundation

/// A reminder to open something. It never runs a model, books or writes tasks.
struct RoutinePrompt: Codable, Equatable, Identifiable {
    enum Target: Codable, Hashable {
        case morning, evening, specialist(Specialist)

        static let all: [Self] = [.morning, .evening] + Specialist.allCases.map(specialist)

        var title: String {
            switch self {
            case .morning: "Morning briefing"
            case .evening: "Evening review"
            case .specialist(let role): role.title
            }
        }
    }

    var id = UUID()
    var target = Target.morning
    /// Gregorian weekday, 1 is Sunday. Nil means daily.
    var weekday: Int?
    /// Local wall-clock minute of the day.
    var minute = 540
    var paused = false
    /// Everything up to this instant is handled. The next run is derived, so it follows the current time zone.
    var acknowledged = Date()

    var isValid: Bool { (0..<1440).contains(minute) && weekday.map { (1...7).contains($0) } != false }

    /// At most one run per local day. A skipped DST hour runs just after the gap; a repeated hour runs once.
    func next(in calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        var from = acknowledged
        let parts = calendar.dateComponents([.hour, .minute], from: acknowledged)
        if parts.hour! * 60 + parts.minute! >= minute,
           let tomorrow = calendar.date(byAdding: .day, value: 1, to: acknowledged) {
            from = calendar.startOfDay(for: tomorrow).addingTimeInterval(-1)
        }
        return calendar.nextDate(after: from,
                                 matching: DateComponents(hour: minute / 60, minute: minute % 60, weekday: weekday),
                                 matchingPolicy: .nextTime)
    }

    /// Fills only what was clearly said. The owner still has to save.
    mutating func apply(spoken: String) -> Bool {
        var text = spoken.lowercased().replacingOccurrences(of: "a.m.", with: "am")
            .replacingOccurrences(of: "p.m.", with: "pm")
        for (index, name) in ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"].enumerated() {
            text = text.replacingOccurrences(of: "at \(name) ", with: "at \(index + 1) ")
        }
        if text.contains("review my day") { text += " evening" }
        let words = Set(text.split { !$0.isLetter }.map(String.init))
        var heard = false

        let targets: [(String, Target)] = [
            ("email", .specialist(.email)), ("research", .specialist(.research)), ("notes", .specialist(.notes)),
            ("planner", .specialist(.planner)), ("evening", .evening), ("morning", .morning),
        ]
        if let match = targets.first(where: { words.contains($0.0) }) { target = match.1; heard = true }

        let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let day = days.firstIndex(where: { words.contains($0) || words.contains($0 + "s") }) {
            weekday = day + 1
            heard = true
        } else if words.contains("daily") || text.contains("every day") {
            weekday = nil
            heard = true
        }

        // A bare number counts only after "at", or with minutes or am/pm.
        for match in text.matches(of: #/\b(at )?(\d{1,2})(:\d{2})? ?(am|pm)?\b/#) {
            let (_, at, hourText, minuteText, half) = match.output
            guard at != nil || minuteText != nil || half != nil, var hour = Int(hourText) else { continue }
            let minutes = minuteText.flatMap { Int($0.dropFirst()) } ?? 0
            if let half {
                guard (1...12).contains(hour) else { continue }
                hour = hour % 12 + (half == "pm" ? 12 : 0)
            }
            guard hour < 24, minutes < 60 else { continue }
            minute = hour * 60 + minutes
            return true
        }
        if words.contains("noon") { minute = 720; return true }
        return heard
    }
}

extension Workspace {
    /// One overdue prompt at a time, oldest first. Any number of missed runs counts once.
    func duePrompt(at date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> RoutinePrompt? {
        (routinePrompts ?? []).filter { !$0.paused }
            .compactMap { prompt in prompt.next(in: calendar).map { (prompt, $0) } }
            .filter { $0.1 <= date }
            .min { $0.1 < $1.1 }?.0
    }

    /// Adds or changes a reminder. One per target; it starts from `date`, so nothing is overdue on save.
    func saving(_ prompt: RoutinePrompt, at date: Date) -> Workspace {
        var next = prompt
        next.acknowledged = date
        var result = self
        result.routinePrompts = (routinePrompts ?? []).filter { $0.id != next.id && $0.target != next.target } + [next]
        return result
    }

    func removingPrompt(_ id: UUID) -> Workspace {
        var result = self
        let rest = (routinePrompts ?? []).filter { $0.id != id }
        result.routinePrompts = rest.isEmpty ? nil : rest
        return result
    }

    /// Handles the run that is due, or skips the upcoming one.
    func advancingPrompt(_ id: UUID, at date: Date,
                         calendar: Calendar = Calendar(identifier: .gregorian)) -> Workspace {
        var result = self
        guard let index = routinePrompts?.firstIndex(where: { $0.id == id }),
              let next = routinePrompts?[index].next(in: calendar) else { return self }
        result.routinePrompts?[index].acknowledged = max(date, next)
        return result
    }

    func pausingPrompt(_ id: UUID, _ paused: Bool, at date: Date) -> Workspace {
        var result = self
        guard let index = routinePrompts?.firstIndex(where: { $0.id == id }) else { return self }
        result.routinePrompts?[index].paused = paused
        // Resuming never replays what was missed while paused.
        if !paused, let prior = routinePrompts?[index].acknowledged {
            result.routinePrompts?[index].acknowledged = max(prior, date)
        }
        return result
    }
}

extension Workspace {
    /// Use one repeating calendar trigger per reminder. Viewing Example does not pause alerts.
    func alertRuns(after date: Date, limit: Int = 60,
                   calendar: Calendar = Calendar(identifier: .gregorian)) -> [(id: String, date: Date, repeatAt: DateComponents?)] {
        let active = setupComplete ? (routinePrompts ?? []).filter { !$0.paused } : []
        guard !active.isEmpty else { return [] }
        var runs: [(id: String, date: Date, repeatAt: DateComponents?)] = []
        for var prompt in active {
            let skipped = prompt.acknowledged > date
            prompt.acknowledged = max(prompt.acknowledged, date)
            // shortcut: a repeating trigger has no start date. After Skip, queue up to 60 dated
            // requests across all reminders until the next launch can restore repetition.
            for index in 0..<(max(0, limit) / active.count) {
                guard let run = prompt.next(in: calendar) else { break }
                if !skipped {
                    let recurring = DateComponents(hour: prompt.minute / 60, minute: prompt.minute % 60, weekday: prompt.weekday)
                    runs.append((prompt.id.uuidString, run, recurring))
                    break
                }
                runs.append(("\(prompt.id)-\(index)", run, nil))
                prompt.acknowledged = run
            }
        }
        return runs.sorted { $0.date < $1.date }
    }
}
