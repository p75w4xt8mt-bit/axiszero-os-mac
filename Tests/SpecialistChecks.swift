import Foundation

func checkSpecialists() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = WorkspaceFile(url: directory.appending(path: "workspace.json"))
    let blank = Workspace(names: Names(workspace: "Studio", assistant: "Nova"), setupComplete: true)
    let pack = try FocusPack.read(URL(filePath: "Examples/Focus Blocks.json"))
    let install = HiringDecision.approve(PlannerPreview(pack: pack).verify())
    precondition(blank.changing(.planner, to: .active) == nil)
    precondition(blank.changing(.planner, to: .paused) == nil)
    precondition(blank.changing(.email, to: .paused) == nil)
    let packed = install.applying(to: blank)!.changing(.planner, to: .paused)!
    var personal = packed
    personal.personal = PersonalDay(tasks: [DayTask(title: "Quote", due: TaskDay(Date()))],
                                    memory: AssistantMemory(notes: "Local note"))
    var timed = personal
    timed.personal?.tasks[0].dueMinute = 720

    for (index, legacy) in [blank, packed, personal, timed].enumerated() {
        precondition(legacy.version == index + 1)
        try file.save(legacy, replacing: file.load())
        let reopened = try file.load()
        precondition(reopened == legacy)
        let hired = reopened.changing(.email, to: .active)!
        try file.save(hired, replacing: reopened)
        let relaunched = try WorkspaceFile(url: file.url).load()
        precondition(relaunched == hired && relaunched.version == 5)
        precondition(relaunched.changing(.email, to: .available) == legacy)
    }

    let email = try file.load()
    let three = email.changing(.email, to: .paused)!
        .changing(.research, to: .active)!.changing(.notes, to: .active)!
    precondition(three.changing(.email, to: .paused) == nil)
    precondition(three.changing(.notes, to: .active) == nil)
    try file.save(three, replacing: email)
    do {
        try file.save(email, replacing: email)
        preconditionFailure("Overwrote newer specialist hires")
    } catch CocoaError.fileWriteFileExists {}
    let restored = try file.load()
    precondition(restored == three)
    precondition(restored.status(of: .planner) == .paused && restored.focusPack == pack)
    precondition(restored.status(of: .email) == .paused)
    precondition(restored.status(of: .research) == .active && restored.status(of: .notes) == .active)
    precondition(restored.personal == timed.personal)

    var edited = restored.changing(.planner, to: .active)!.changing(.email, to: .active)!
    precondition(edited.status(of: .planner) == .active && edited.status(of: .email) == .active)
    edited.personal?.tasks[0].dueMinute = nil
    edited.personal?.memory.notes = "Edited note"
    let unpacked = HiringDecision.removePack.applying(to: edited)!
    precondition(unpacked.version == 5 && unpacked.status(of: .planner) == .active)
    let repacked = install.applying(to: unpacked)!
    precondition(repacked == edited)
    let noPlanner = repacked.changing(.planner, to: .available)!
    precondition(noPlanner.focusPack == nil && noPlanner.status(of: .planner) == .available)
    precondition(noPlanner.version == 5 && noPlanner.personal == edited.personal)
    let noEmail = noPlanner.changing(.email, to: .available)!
    precondition(noEmail.status(of: .email) == .available && noEmail.status(of: .notes) == .active)
    let cleared = noEmail.changing(.research, to: .available)!.changing(.notes, to: .available)!
    precondition(cleared.version == 3 && cleared.personal == edited.personal)
    try file.save(noEmail, replacing: restored)
    let reopened = try file.load()
    precondition(reopened == noEmail)
    try file.save(cleared, replacing: reopened)
    let final = try file.load()
    precondition(final == cleared)

    let encoded = try JSONEncoder().encode(restored)
    let fields = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    let activeEmail: [String: Any] = ["role": "email", "version": 1, "paused": false]
    func reject(_ edits: [String: Any]) throws {
        let invalid = try JSONSerialization.data(withJSONObject: fields.merging(edits) { _, edit in edit })
        try invalid.write(to: file.url)
        do {
            _ = try file.load()
            preconditionFailure("Loaded invalid specialist hires")
        } catch is DecodingError {} catch CocoaError.fileReadCorruptFile {}
        let preserved = try Data(contentsOf: file.url)
        precondition(preserved == invalid)
    }
    try reject(["version": 4])
    try reject(["version": 6])
    try reject(["specialistHires": NSNull()])
    try reject(["specialistHires": []])
    try reject(["specialistHires": [activeEmail, activeEmail]])
    try reject(["specialistHires": [activeEmail.merging(["version": 2]) { _, edit in edit }]])
    for role in ["planner", "unknown"] {
        try reject(["specialistHires": [activeEmail.merging(["role": role]) { _, edit in edit }]])
    }
    // The legacy decoder ignores the specialist field and rejects the remaining version 5 workspace.
    var legacyFields = fields
    legacyFields.removeValue(forKey: "specialistHires")
    let legacyView = try JSONDecoder().decode(Workspace.self, from: JSONSerialization.data(withJSONObject: legacyFields))
    do {
        try legacyView.validate()
        preconditionFailure("Accepted version 5 without specialists")
    } catch CocoaError.fileReadCorruptFile {}
    print("Specialist migrations, lifecycle, stale save, relaunch and format rejection passed")
}
