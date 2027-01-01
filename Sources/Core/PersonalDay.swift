import Foundation

// A task keeps its calendar day when the owner travels. Completion is an instant.
struct TaskDay: Codable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    init(_ date: Date) {
        let calendar = Calendar(identifier: .gregorian)
        year = calendar.component(.year, from: date)
        month = calendar.component(.month, from: date)
        day = calendar.component(.day, from: date)
    }

    var date: Date? {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    static func < (lhs: TaskDay, rhs: TaskDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    static func minute(at date: Date, roundingUp: Bool = false) -> Int {
        let parts = Calendar(identifier: .gregorian).dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let minute = parts.hour! * 60 + parts.minute!
        return roundingUp && (parts.second! > 0 || parts.nanosecond! > 0) ? minute + 1 : minute
    }
}

struct DayTask: Identifiable, Codable, Equatable {
    enum Priority: String, CaseIterable, Codable { case high, normal, low }

    var id = UUID()
    var title = ""
    var priority = Priority.normal
    var planned: TaskDay? = TaskDay(Date())
    var due: TaskDay?
    var minutes: Int?
    var completedAt: Date?
    var dueMinute: Int?
    var salesLeadID: String?
    var owner: String?
    var brainNoteID: UUID?
}

struct AssistantMemory: Codable, Equatable {
    enum Focus: String, CaseIterable, Codable { case anytime, morning, afternoon, evening }

    var start = 540
    var end = 1020
    var focus = Focus.anytime
    var priorities = ""
    var notes = ""
}

struct PersonalDay: Codable, Equatable {
    var showingTasks = true
    var tasks: [DayTask] = []
    var memory = AssistantMemory()
}
