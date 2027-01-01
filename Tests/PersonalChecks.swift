import Foundation

func checkPersonal() throws {
    func day(_ year: Int, _ month: Int, _ day: Int) throws -> TaskDay {
        try JSONDecoder().decode(TaskDay.self, from: Data("""
            {"year":\(year),"month":\(month),"day":\(day)}
            """.utf8))
    }

    var personal = PersonalDay(tasks: [DayTask(title: String(repeating: "é", count: 160),
                                              planned: try day(1, 1, 1), due: try day(9999, 12, 31),
                                              minutes: 1440)])
    personal.memory = AssistantMemory(start: 0, end: 1439, priorities: String(repeating: "p", count: 240),
                                      notes: String(repeating: "n", count: 2000))
    let restored = try JSONDecoder().decode(PersonalDay.self, from: JSONEncoder().encode(personal))
    try restored.validate()
    precondition(restored == personal)

    func reject(_ change: (inout PersonalDay) throws -> Void) throws {
        var corrupt = personal
        try change(&corrupt)
        do {
            try corrupt.validate()
            preconditionFailure("Accepted corrupt personal data")
        } catch CocoaError.fileReadCorruptFile {}
    }

    try reject { $0.tasks += $0.tasks }
    try reject { $0.tasks[0].title = " \n\t" }
    try reject { $0.tasks[0].title += "x" }
    for invalid in ["", " ", " Alex ", "A\nB", "A\0B", String(repeating: "é", count: 121)] {
        try reject { $0.tasks[0].owner = invalid }
    }
    try reject { $0.tasks[0].minutes = 0 }
    try reject { $0.tasks[0].minutes = 1441 }
    try reject { $0.tasks[0].dueMinute = -1 }
    try reject { $0.tasks[0].dueMinute = 1440 }
    try reject {
        $0.tasks[0].due = nil
        $0.tasks[0].dueMinute = 720
    }
    try reject { $0.memory.start = -1 }
    try reject { $0.memory.start = $0.memory.end }
    try reject { $0.memory.end = 1440 }
    try reject { $0.memory.priorities += "x" }
    try reject { $0.memory.notes += "x" }
    try reject { $0.tasks[0].planned = try day(1900, 2, 29) }
    try reject { $0.tasks[0].due = try day(2024, 4, 31) }
    try reject { $0.tasks[0].due = try day(Int.min, 1, 1) }
    try reject { $0.tasks[0].due = try day(2024, Int.max, 1) }
    try reject { $0.tasks[0].due = try day(2024, 1, Int.max) }
    personal.tasks[0].planned = try day(2000, 2, 29)
    try personal.validate()

    let now = Date()
    let today = TaskDay(now)
    let past = try day(1, 1, 1)
    let future = try day(9999, 12, 31)
    personal.tasks = [
        DayTask(title: "Done", priority: .high, due: past, completedAt: now),
        DayTask(title: "No due date"),
        DayTask(title: "High future", priority: .high, due: future),
        DayTask(title: "First today", priority: .low, due: today),
        DayTask(title: "Overdue", due: past),
        DayTask(title: "Second today", due: today),
        DayTask(title: "High today", priority: .high, due: today),
    ]
    try personal.validate()
    precondition(personal.orderedTasks.map(\.title) == [
        "Overdue", "High today", "High future", "Second today", "No due date", "First today", "Done",
    ])
    print("Personal data validation, roundtrip, dates and ordering checks passed")
}

func checkPersonalWorkspace() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = WorkspaceFile(url: dir.appending(path: "workspace.json"))
    let pack = try FocusPack.read(URL(filePath: "Examples/Focus Blocks.json"))
    let install = HiringDecision.approve(PlannerPreview(pack: pack).verify())
    let original = Workspace(names: Names(workspace: "Studio", assistant: "Nova"), setupComplete: true)
    let packed = install.applying(to: original)!
    for prior in [original, packed] {
        try file.save(prior, replacing: file.load())
        var next = try file.load()
        precondition(next == prior && next.personal == nil)
        next.personal = PersonalDay(tasks: [DayTask(title: "Quote", priority: .high)],
                                    memory: AssistantMemory(focus: .morning, notes: "Local only"))
        try file.save(next, replacing: prior)
        let reopened = try file.load()
        precondition(reopened == next && reopened.version == 3 && reopened.names == original.names)
        var timed = reopened
        timed.personal?.tasks[0].due = TaskDay(Date())
        timed.personal?.tasks[0].dueMinute = 720
        try file.save(timed, replacing: reopened)
        let roundTrip = try file.load()
        precondition(roundTrip == timed && roundTrip.version == 4 && roundTrip.personal?.tasks[0].owner == nil)
        var owned = roundTrip
        owned.personal?.tasks[0].owner = String(repeating: "é", count: 120)
        try file.save(owned, replacing: roundTrip)
        let restoredOwner = try file.load()
        precondition(restoredOwner == owned && owned.version == 8)
        owned.version = 4
        precondition((try? owned.validate()) == nil)
        owned = restoredOwner
        owned.personal?.tasks[0].owner = nil
        precondition(owned == roundTrip)
        try file.save(owned, replacing: restoredOwner)
        timed.version = 3
        do {
            try timed.validate()
            preconditionFailure("An older app could silently discard a due time")
        } catch CocoaError.fileReadCorruptFile {}
        timed.personal?.tasks[0].dueMinute = nil
        precondition(timed.version == 3)
        try file.save(reopened, replacing: roundTrip)
        let hired = install.applying(to: reopened) ?? reopened
        precondition(hired.version == 3 && hired.focusPack == pack)
        precondition(!HiringInterview.draftInstructions(for: hired).contains("Local only"))
        for action in [HiringDecision.removePack, .undo] {
            let cleared = action.applying(to: hired)!
            try cleared.validate()
            precondition(cleared.personal == reopened.personal && cleared.version == 3)
        }
        var edited = reopened
        edited.personal?.tasks[0].completedAt = Date()
        edited.personal?.showingTasks = false
        edited.personal?.memory.notes = ""
        try file.save(edited, replacing: reopened)
        let saved = try file.load()
        precondition(saved == edited && !saved.showingTasks)
        do {
            try file.save(reopened, replacing: reopened)
            preconditionFailure("Overwrote a newer personal list")
        } catch CocoaError.fileWriteFileExists {}
        edited.personal?.tasks[0].title = " "
        do {
            try file.save(edited, replacing: saved)
            preconditionFailure("Saved an invalid edit")
        } catch CocoaError.fileReadCorruptFile {}
        let preserved = try file.load()
        precondition(preserved == saved)
    }
    print("Personal migration, sample isolation, memory removal and save recovery passed")
}
