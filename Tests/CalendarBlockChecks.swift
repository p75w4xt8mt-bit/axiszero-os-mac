import Foundation

func checkCalendarBlock() throws {
    let calendar = Calendar(identifier: .gregorian)
    let now = calendar.date(from: DateComponents(year: 2025, month: 2, day: 12, hour: 8))!
    let task = DayTask(title: "Write draft", planned: TaskDay(now))
    let personal = PersonalDay(tasks: [task])
    let block = CalendarBlock(title: task.title, minutes: 540..<570, on: now, calendar: calendar)!
    precondition(block.end.timeIntervalSince(block.start) == 1800)
    precondition(block.matches(title: task.title, start: block.start, end: block.end))
    precondition(!block.matches(title: "Something else", start: block.start, end: block.end))
    precondition(block.stillSuggested(in: personal, at: now, calendar: calendar, busy: [], blockMinutes: 30))
    precondition(!block.stillSuggested(in: personal, at: now, calendar: calendar, busy: [560..<600], blockMinutes: 30))
    precondition(block.stillSuggested(in: personal, at: now, calendar: calendar, busy: [570..<600], blockMinutes: 30))
    precondition(!block.stillSuggested(in: PersonalDay(), at: now, calendar: calendar, busy: [], blockMinutes: 30))
    precondition(!block.isCurrent(at: block.start.addingTimeInterval(1), calendar: calendar))
    precondition(!block.isCurrent(at: block.day.end, calendar: calendar))

    var pacific = calendar
    pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let spring = pacific.date(from: DateComponents(year: 2025, month: 3, day: 9))!
    let fall = pacific.date(from: DateComponents(year: 2025, month: 11, day: 2))!
    precondition(CalendarBlock(title: task.title, minutes: 120..<150, on: spring, calendar: pacific) == nil)
    precondition(CalendarBlock(title: task.title, minutes: 90..<210, on: spring, calendar: pacific) == nil)
    precondition(CalendarBlock(title: task.title, minutes: 75..<105, on: fall, calendar: pacific) == nil)
    let afterTransition = CalendarBlock(title: task.title, minutes: 180..<210, on: fall, calendar: pacific)!
    var utc = calendar
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    precondition(!afterTransition.isCurrent(at: fall, calendar: utc))

    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try block.claim(in: directory)
    // An ambiguous response may leave no visible event, and a new preview may use another title.
    let retry = CalendarBlock(title: "New title", minutes: block.minutes, on: now, calendar: calendar)!
    do {
        try retry.claim(in: directory)
        preconditionFailure("Allowed a retry after an ambiguous calendar write")
    } catch CocoaError.fileWriteFileExists {}
    let later = CalendarBlock(title: task.title, minutes: 570..<600, on: now, calendar: calendar)!
    try later.claim(in: directory)
    print("Calendar block time, conflict, duplicate and ambiguous write checks passed")
}
