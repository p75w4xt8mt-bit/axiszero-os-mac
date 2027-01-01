import Foundation

enum ReviewChoice: Hashable { case keep, tomorrow, complete }

struct MorningBriefing {
    var priorities: [DayTask]
    var overdue: [DayTask]
    var available: [Range<Int>]
    var block: Range<Int>?
    var reason: String?
}

extension PersonalDay {
    func briefing(at date: Date, busy: [Range<Int>], blockMinutes: Int?) -> MorningBriefing {
        let open = unfinished(at: date)
        let available = availability(at: date, busy: busy)
        var result = MorningBriefing(priorities: Array(open.prefix(3)),
                                     overdue: open.filter { $0.isOverdue(at: date) },
                                     available: available)
        guard let blockMinutes, let first = result.priorities.first else { return result }
        guard !first.isOverdue(at: date) else {
            result.reason = "The first priority has already missed its deadline."
            return result
        }

        let duration = first.minutes ?? blockMinutes
        let deadline = first.due == TaskDay(date) ? first.dueMinute : nil
        let preference: Range<Int>
        switch memory.focus {
        case .anytime: preference = 0..<1440
        case .morning: preference = 0..<720
        case .afternoon: preference = 720..<1080
        case .evening: preference = 1080..<1440
        }

        func firstBlock(in window: Range<Int>) -> Range<Int>? {
            for slot in available {
                let start = max(slot.lowerBound, window.lowerBound)
                let end = min(slot.upperBound, window.upperBound, deadline ?? 1440)
                if duration > 0, duration <= end - start {
                    return start..<(start + duration)
                }
            }
            return nil
        }

        result.block = firstBlock(in: preference) ?? firstBlock(in: 0..<1440)
        if result.block == nil {
            if let deadline {
                let time = deadline == 720 ? "noon" : clock(deadline)
                result.reason = "No suitable time before \(time)."
            } else {
                result.reason = "No suitable time remains in your working hours today."
            }
        }
        return result
    }

    private func availability(at date: Date, busy: [Range<Int>]) -> [Range<Int>] {
        var start = max(memory.start, TaskDay.minute(at: date, roundingUp: true))
        let end = memory.end
        guard start < end else { return [] }
        var available: [Range<Int>] = []
        for slot in busy.sorted(by: { $0.lowerBound < $1.lowerBound }) where !slot.isEmpty {
            if slot.lowerBound >= end { break }
            if start < slot.lowerBound { available.append(start..<slot.lowerBound) }
            start = max(start, slot.upperBound)
            if start >= end { return available }
        }
        available.append(start..<end)
        return available
    }

    func unfinished(at date: Date) -> [DayTask] {
        let today = TaskDay(date)
        return orderedTasks(at: date).filter { $0.isUnfinished(on: today) }
    }

    func completed(on date: Date) -> [DayTask] {
        let day = TaskDay(date)
        return tasks.filter { $0.completedAt.map(TaskDay.init) == day }
    }

    func reviewing(_ choices: [UUID: ReviewChoice], at date: Date) -> PersonalDay {
        let today = TaskDay(date)
        let tomorrow = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: date).map(TaskDay.init)
        var result = self
        for (index, task) in tasks.enumerated() where task.isUnfinished(on: today) {
            switch choices[task.id, default: .keep] {
            case .keep: break
            case .tomorrow:
                if let tomorrow { result.tasks[index].planned = tomorrow }
            case .complete:
                result.tasks[index].completedAt = date
            }
        }
        return result
    }
}

private extension DayTask {
    func isUnfinished(on day: TaskDay) -> Bool {
        completedAt == nil && planned.map { $0 <= day } != false
    }
}
