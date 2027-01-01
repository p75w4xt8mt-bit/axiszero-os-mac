import Foundation

func checkDailyRoutines() throws {
    let calendar = Calendar(identifier: .gregorian)
    func date(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    let now = date(28)
    let today = TaskDay(now)
    let tomorrow = TaskDay(date(29))
    let quote = DayTask(title: "Studio quote", priority: .high, planned: today, due: today, dueMinute: 720)
    let second = DayTask(title: "Send mock invoice", planned: today, due: today, dueMinute: 1020)
    let nextWeek = DayTask(title: "Plan next workshop", priority: .high,
                           planned: TaskDay(calendar.date(byAdding: .day, value: 7, to: now)!))
    var personal = PersonalDay(tasks: [second, nextWeek, quote],
                               memory: AssistantMemory(start: 570, end: 1020, focus: .morning))
    let busy = [585..<600, 570..<590, 575..<580, 1020..<1100, 530..<550]
    let brief = personal.briefing(at: now, busy: busy, blockMinutes: 45)
    precondition(brief.priorities == [quote, second] && brief.overdue.isEmpty)
    precondition(brief.available == [600..<1020] && brief.block == 600..<645 && brief.reason == nil)
    let blocked = personal.briefing(at: now, busy: [570..<720], blockMinutes: 45)
    precondition(blocked.block == nil && blocked.reason == "No suitable time before noon.")
    let paused = personal.briefing(at: now, busy: busy, blockMinutes: nil)
    precondition(paused.priorities == brief.priorities && paused.available == brief.available)
    precondition(paused.block == nil && paused.reason == nil)
    let empty = PersonalDay().briefing(at: now, busy: [], blockMinutes: 30)
    precondition(empty.priorities.isEmpty && empty.overdue.isEmpty && empty.block == nil && empty.reason == nil)

    personal.tasks[2].minutes = 20
    personal.memory.focus = .afternoon
    let late = personal.briefing(at: date(28, 10, 15).addingTimeInterval(1), busy: busy, blockMinutes: 45)
    precondition(late.available == [616..<1020] && late.block == 616..<636)
    personal.tasks[2].dueMinute = nil
    precondition(personal.briefing(at: now, busy: busy, blockMinutes: 45).block == 720..<740)
    personal.tasks[2] = quote

    let noon = date(28, 12)
    precondition(!quote.isOverdue(at: date(28, 11, 59)) && quote.isOverdue(at: noon))
    var dateOnly = second
    dateOnly.dueMinute = nil
    precondition(!dateOnly.isOverdue(at: date(28, 23, 59)) && dateOnly.isOverdue(at: date(29, 0)))
    precondition(second.willBeOverdueTomorrow(at: now) && !nextWeek.willBeOverdueTomorrow(at: now))
    let overdue = personal.briefing(at: noon, busy: [], blockMinutes: 45)
    precondition(overdue.overdue == [quote] && overdue.block == nil && overdue.reason != nil)
    precondition(personal.briefing(at: date(28, 17), busy: [], blockMinutes: 45).available.isEmpty)

    let past = DayTask(title: "Past deadline", priority: .low, planned: TaskDay(date(27)), due: TaskDay(date(27)))
    let early = DayTask(title: "Early deadline", priority: .high, planned: nil, due: today, dueMinute: 660)
    let tie = DayTask(title: "Same deadline", priority: .high, planned: today, due: today, dueMinute: 720)
    let ranked = PersonalDay(tasks: [quote, tie, early, past, nextWeek]).briefing(at: now, busy: [], blockMinutes: nil)
    precondition(ranked.priorities == [past, early, quote] && ranked.overdue == [past])

    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = WorkspaceFile(url: folder.appending(path: "workspace.json"))
    let alreadyDone = DayTask(title: "Closed", planned: today, due: today, completedAt: date(27))
    personal.tasks.append(alreadyDone)
    var original = Workspace()
    original.personal = personal
    try file.save(original, replacing: Workspace())
    let bytes = try Data(contentsOf: file.url)
    let choices: [UUID: ReviewChoice] = [
        quote.id: .complete, second.id: .tomorrow, nextWeek.id: .complete, alreadyDone.id: .tomorrow, UUID(): .tomorrow,
    ]
    precondition(personal.reviewing([quote.id: .keep], at: now) == personal)
    let preview = personal.reviewing(choices, at: now)
    let afterPreview = try Data(contentsOf: file.url)
    precondition(afterPreview == bytes)
    precondition(preview.completed(on: now).map(\.id) == [quote.id] && preview.completed(on: date(27)) == [alreadyDone])
    precondition(preview.unfinished(at: now).isEmpty && preview.reviewing(choices, at: now) == preview)
    precondition(!preview.tasks[2].isOverdue(at: noon) && !preview.tasks[2].willBeOverdueTomorrow(at: now))
    var confirmed = original
    confirmed.personal = preview
    var invalid = confirmed
    invalid.personal?.tasks[0].dueMinute = 1440
    do {
        try file.save(invalid, replacing: original)
        preconditionFailure("Saved an invalid review")
    } catch CocoaError.fileReadCorruptFile {}
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
    do {
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        try file.save(confirmed, replacing: original)
        preconditionFailure("Saved a review in a read-only directory")
    } catch CocoaError.fileWriteNoPermission {}
    let afterFailure = try Data(contentsOf: file.url)
    precondition(afterFailure == bytes)
    try file.save(confirmed, replacing: original)
    let restored = try file.load()
    var carried = second
    carried.planned = tomorrow
    precondition(restored == confirmed && restored.personal?.unfinished(at: date(29)) == [carried])
    precondition(restored.personal?.briefing(at: date(29), busy: [], blockMinutes: 30).overdue == [carried])
    precondition(restored.personal?.tasks[1] == nextWeek)
    print("Briefing, focus, deadlines, review preview, failed save and reload checks passed")
}
