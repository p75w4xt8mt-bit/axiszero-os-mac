import Foundation

private extension TaskDay {
    var isValid: Bool {
        guard (1...9999).contains(year), (1...12).contains(month) else { return false }
        // Check Gregorian rules directly so validity is independent of time zone and calendar cutover.
        let leap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
        let daysInMonth = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return (1...daysInMonth[month - 1]).contains(day)
    }
}

extension DayTask {
    static func trimmedOwner(_ owner: String?) -> String? {
        guard let value = owner?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    static func validOwner(_ owner: String?) -> Bool {
        guard let owner else { return true }
        return trimmedOwner(owner) == owner && owner.count <= 120 &&
            owner.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    var titleWithOwner: String {
        owner.map { "\(title) · Owner: \($0)" } ?? title
    }

    func isOverdue(at date: Date) -> Bool {
        isOverdue(on: TaskDay(date), minute: TaskDay.minute(at: date))
    }

    fileprivate func isOverdue(on day: TaskDay, minute: Int) -> Bool {
        guard completedAt == nil, let due else { return false }
        return due < day || (due == day && minute >= (dueMinute ?? 1440))
    }

    func willBeOverdueTomorrow(at date: Date) -> Bool {
        guard completedAt == nil, let due else { return false }
        return due <= TaskDay(date)
    }
}

extension PersonalDay {
    func validate() throws {
        guard memory.start >= 0, memory.start < memory.end, memory.end <= 1439,
              memory.priorities.count <= 240,
              memory.notes.count <= 2000 else {
            throw CocoaError(.fileReadCorruptFile)
        }

        var ids = Set<UUID>()
        for task in tasks {
            guard ids.insert(task.id).inserted,
                  task.salesLeadID.map({ !$0.isEmpty && $0.utf8.count <= LeadCSV.byteLimit }) != false,
                  DayTask.validOwner(task.owner),
                  task.title.count <= 160,
                  !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  task.planned?.isValid != false,
                  task.due?.isValid != false,
                  task.dueMinute.map({ task.due != nil && (0..<1440).contains($0) }) != false,
                  task.minutes.map({ (1...1440).contains($0) }) != false else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    var orderedTasks: [DayTask] {
        orderedTasks(at: Date())
    }

    func orderedTasks(at date: Date) -> [DayTask] {
        let today = TaskDay(date)
        let minute = TaskDay.minute(at: date)
        func sortKey(_ task: DayTask) -> (Int, Int, Int, Int, Int, Int) {
            let status = task.completedAt != nil ? 2 : task.isOverdue(on: today, minute: minute) ? 0 : 1
            let priority = task.priority == .high ? 0 : task.priority == .normal ? 1 : 2
            return (status, priority, task.due?.year ?? Int.max, task.due?.month ?? 12,
                    task.due?.day ?? 31, task.dueMinute ?? 1440)
        }
        return tasks.sorted { sortKey($0) < sortKey($1) }
    }
}
