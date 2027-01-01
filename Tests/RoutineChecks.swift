import Foundation

func checkRoutinePrompts() throws {
    precondition(RoutineAlerts.permissionIssue(.denied) == .blocked)
    precondition(RoutineAlerts.permissionIssue(.notDetermined) == .unavailable)
    precondition(RoutineAlerts.permissionIssue(.authorized) == nil)
    precondition(RoutineAlerts.permissionIssue(.provisional) == nil)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }
    func prompt(_ hour: Int, _ minute: Int, after date: Date, weekday: Int? = nil) -> RoutinePrompt {
        RoutinePrompt(weekday: weekday, minute: hour * 60 + minute, acknowledged: date)
    }

    precondition(prompt(9, 0, after: at(6, 1, 8)).next(in: calendar) == at(6, 1, 9))
    precondition(prompt(9, 0, after: at(6, 1, 9)).next(in: calendar) == at(6, 2, 9))
    // 2027-06-07 is a Monday.
    precondition(prompt(9, 0, after: at(6, 1, 8), weekday: 2).next(in: calendar) == at(6, 7, 9))
    precondition(prompt(9, 0, after: at(6, 7, 9), weekday: 2).next(in: calendar) == at(6, 14, 9))
    // Spring forward: 2:30 does not exist on March 14.
    precondition(prompt(2, 30, after: at(3, 13, 3)).next(in: calendar) == at(3, 14, 3))
    precondition(prompt(2, 30, after: at(3, 14, 3)).next(in: calendar) == at(3, 15, 2, 30))
    // Fall back: 1:30 happens twice on November 7 and runs once.
    let first = prompt(1, 30, after: at(11, 6, 2)).next(in: calendar)!
    precondition(calendar.component(.day, from: first) == 7)
    precondition(prompt(1, 30, after: first).next(in: calendar) == at(11, 8, 1, 30))
    precondition(prompt(1, 30, after: first.addingTimeInterval(3600)).next(in: calendar) == at(11, 8, 1, 30))

    let blank = Workspace(setupComplete: true)
    var legacy = [blank]
    var next = blank
    next.plannerVersion = 1
    next.focusPack = try FocusPack.read(URL(filePath: "Examples/Focus Blocks.json"))
    legacy.append(next)
    next.personal = PersonalDay(tasks: [DayTask(title: "Quote", due: TaskDay(at(6, 1, 9)))])
    legacy.append(next)
    next.personal?.tasks[0].dueMinute = 720
    legacy.append(next)
    legacy.append(next.changing(.email, to: .active)!)

    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = WorkspaceFile(url: directory.appending(path: "workspace.json"))
    for (index, old) in legacy.enumerated() {
        precondition(old.version == index + 1)
        try file.save(old, replacing: file.load())
        let added = old.saving(prompt(9, 0, after: .distantPast), at: at(6, 1, 8))
        try file.save(added, replacing: old)
        let reopened = try file.load()
        precondition(reopened == added && reopened.version == 6)
        precondition(reopened.removingPrompt(added.routinePrompts![0].id) == old)
    }

    let one = blank.saving(prompt(9, 0, after: .distantPast), at: at(6, 1, 8))
    let id = one.routinePrompts![0].id
    precondition(one.duePrompt(at: at(6, 1, 8, 59), calendar: calendar) == nil)
    // Days of missed runs make one prompt, and handling it clears them all.
    precondition(one.duePrompt(at: at(6, 5, 10), calendar: calendar)?.id == id)
    let handled = one.advancingPrompt(id, at: at(6, 5, 10), calendar: calendar)
    precondition(handled.duePrompt(at: at(6, 5, 23), calendar: calendar) == nil)
    precondition(handled.routinePrompts![0].next(in: calendar) == at(6, 6, 9))
    let skipped = handled.advancingPrompt(id, at: at(6, 5, 11), calendar: calendar)
    precondition(skipped.routinePrompts![0].next(in: calendar) == at(6, 7, 9))
    let resumed = skipped.pausingPrompt(id, true, at: at(6, 5, 12)).pausingPrompt(id, false, at: at(6, 5, 13))
    precondition(resumed.routinePrompts![0].next(in: calendar) == at(6, 7, 9))
    let paused = one.pausingPrompt(id, true, at: at(6, 1, 8))
    precondition(paused.duePrompt(at: at(6, 5, 10), calendar: calendar) == nil)
    precondition(paused.pausingPrompt(id, false, at: at(6, 5, 10)).duePrompt(at: at(6, 5, 10), calendar: calendar) == nil)
    let replaced = one.saving(prompt(17, 0, after: .distantPast), at: at(6, 1, 8))
    precondition(replaced.routinePrompts!.count == 1 && replaced.routinePrompts![0].minute == 1020)

    // Mac notifications are independent of which screen was open at quit.
    var shown = one
    shown.personal = PersonalDay()
    let queued = shown.alertRuns(after: at(6, 5, 10), calendar: calendar)
    precondition(queued.count == 1 && queued[0].date == at(6, 6, 9) && queued[0].id == id.uuidString)
    precondition(queued[0].repeatAt == DateComponents(hour: 9, minute: 0))
    let skipAhead = shown.advancingPrompt(id, at: at(6, 1, 8), calendar: calendar)
    let dated = skipAhead.alertRuns(after: at(6, 1, 8), calendar: calendar)
    precondition(dated.count == 60 && dated.first?.date == at(6, 2, 9) && dated.allSatisfy { $0.repeatAt == nil })
    precondition(skipAhead.alertRuns(after: at(6, 1, 10), calendar: calendar).first?.repeatAt != nil)
    precondition(shown.alertRuns(after: at(6, 1, 8), calendar: calendar)[0].date == at(6, 1, 9))
    precondition(shown.advancingPrompt(id, at: at(6, 5, 10), calendar: calendar)
        .advancingPrompt(id, at: at(6, 5, 11), calendar: calendar)
        .alertRuns(after: at(6, 5, 11), calendar: calendar)[0].date == at(6, 7, 9))
    precondition(shown.pausingPrompt(id, true, at: at(6, 5, 10)).alertRuns(after: at(6, 5, 10), calendar: calendar).isEmpty)
    precondition(shown.removingPrompt(id).alertRuns(after: at(6, 5, 10), calendar: calendar).isEmpty)
    precondition(shown.saving(prompt(17, 0, after: .distantPast), at: at(6, 5, 10))
        .alertRuns(after: at(6, 5, 10), calendar: calendar).first?.date == at(6, 5, 17))
    var hidden = shown
    hidden.personal?.showingTasks = false
    precondition(hidden.alertRuns(after: at(6, 5, 10), calendar: calendar).count == 1)
    var unready = shown
    unready.setupComplete = false
    precondition(unready.alertRuns(after: at(6, 5, 10), calendar: calendar).isEmpty)
    var many = shown
    for (index, target) in RoutinePrompt.Target.all.enumerated() {
        many = many.saving(RoutinePrompt(target: target, weekday: index % 2 == 0 ? nil : 2, minute: 600 + index), at: at(6, 1, 8))
    }
    let all = many.alertRuns(after: at(6, 1, 8), calendar: calendar)
    precondition(all.count == 6 && Set(all.map(\.id)).count == 6 && all.allSatisfy { $0.date > at(6, 1, 8) })
    precondition(all.filter { $0.repeatAt?.weekday == 2 }.count == 3)
    precondition(zip(all, all.dropFirst()).allSatisfy { $0.date <= $1.date })
    // The skipped 2:30 on March 14 is queued once, at 3:00.
    var gap = Workspace(setupComplete: true)
    gap.personal = PersonalDay()
    gap = gap.saving(prompt(2, 30, after: .distantPast), at: at(3, 13, 3))
    let spring = gap.alertRuns(after: at(3, 13, 3), calendar: calendar)
    precondition(spring.first?.date == at(3, 14, 3) && spring.first?.repeatAt?.minute == 30)

    var spoken = RoutinePrompt()
    precondition(spoken.apply(spoken: "Email every Monday at 4:15 p.m."))
    precondition(spoken.target == .specialist(.email) && spoken.weekday == 2 && spoken.minute == 975)
    precondition(spoken.apply(spoken: "evening review daily at 12 am"))
    precondition(spoken.target == .evening && spoken.weekday == nil && spoken.minute == 0)
    precondition(spoken.apply(spoken: "Remind me to review my day every Friday at four pm"))
    precondition(spoken.target == .evening && spoken.weekday == 6 && spoken.minute == 960)
    precondition(spoken.apply(spoken: "morning daily at 9am") && spoken.minute == 540)
    let before = spoken
    precondition(!spoken.apply(spoken: "I have 3 things at 99") && spoken == before)

    let encoded = try JSONEncoder().encode(one)
    let fields = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let row = (fields["routinePrompts"] as! [[String: Any]])[0]
    // The notification choice is a Mac preference. The saved reminder keeps its 4C fields.
    precondition(Set(row.keys) == ["id", "target", "minute", "paused", "acknowledged"])
    func edited(_ key: String, _ value: Any) -> [String: Any] { row.merging([key: value]) { _, new in new } }
    let invalid: [[String: Any]] = [
        ["version": 5], ["routinePrompts": []], ["routinePrompts": [row, row]],
        ["routinePrompts": [edited("minute", 1440)]], ["routinePrompts": [edited("weekday", 8)]],
    ]
    for change in invalid {
        try JSONSerialization.data(withJSONObject: fields.merging(change) { _, new in new }).write(to: file.url)
        do {
            _ = try file.load()
            preconditionFailure("Loaded an invalid reminder")
        } catch CocoaError.fileReadCorruptFile {}
    }
    print("Reminder schedule, DST, overdue, notification queue, migration and rejection checks passed")
}
