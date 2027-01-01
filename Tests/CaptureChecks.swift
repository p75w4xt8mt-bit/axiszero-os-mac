import Foundation

func checkCapture() throws {
    #if !FIRST_USE
    var workspace = Workspace()
    func shortcut(_ current: LocalCommand? = nil, voice: VoicePhase = .idle, blocked: Bool = false) -> LocalCommand? {
        LocalCommand.quickCapture(in: workspace, current: current, voice: voice, blocked: blocked)
    }
    assert(shortcut() == nil)
    workspace.setupComplete = true
    assert(shortcut() == .capture("") && workspace.personal == nil)
    workspace.personal = PersonalDay(tasks: [DayTask(title: "Keep this")])
    assert(shortcut() == .capture("") && workspace.personal?.tasks.count == 1)
    assert(shortcut(.capture("")) == nil && shortcut(.capture("Draft")) == nil && shortcut(.guide) == nil)
    assert(shortcut(blocked: true) == nil)
    for phase in [VoicePhase.connecting, .listening, .transcribing, .thinking, .speaking] {
        assert(shortcut(voice: phase) == nil)
    }
    #endif
    assert(LocalCommand("Add a task to review meeting notes Friday at 2 PM.") == .capture("review meeting notes Friday at 2 PM."))
    assert(LocalCommand("What can I do?") == .guide)
    assert(LocalCommand("Remember that I prefer mornings") == .remember("I prefer mornings"))
    assert(LocalCommand("What do you remember?") == .search(""))
    assert(LocalCommand("Forget that note.") == .forget(""))
    assert(LocalCommand("Brain dump: One\nTwo") == .dump("One\nTwo"))
    assert(LocalCommand("Hire my Email Assistant") == nil)
    assert(LocalCommand("Forgetful") == nil)
    let task = DayTask.capture("call Sam Friday at 2 PM.")
    assert(task.title == "call Sam" && task.dueMinute == 840 && task.planned == task.due)
    assert(Calendar(identifier: .gregorian).component(.weekday, from: task.due!.date!) == 6)
    let planned = DayTask.capture("review the quote tomorrow")
    assert(planned.title == "review the quote" && planned.due == nil)
    assert(DayTask.capture("call Sam Friday at 2").due == nil)
    assert(DayTask.capture("call Sam Friday or Monday").title == "call Sam Friday or Monday")
    let output = #"[{"title":"Review the quote","priority":"high"},{"title":"Call Sam","priority":"low"}]"#
    guard case .notes(var items) = try SpecialistDraft.parse(output, role: .notes, first: "Review and call") else { fatalError() }
    items[0].selected = true
    let day = try MeetingAction.adding(items, to: PersonalDay())
    assert(day.tasks.count == 1 && day.tasks[0].priority == .high)
    var existing = day
    existing.tasks[0].owner = "Alex"
    existing.tasks.append(DayTask(title: "review the quote", completedAt: Date()))
    let matches = MeetingAction.matches(planned.title.uppercased(), in: existing.tasks)
    assert(matches == [.open(existing.tasks[0])])
    assert((try? MeetingAction.adding(items, to: existing)) == nil)
    items[0].keptMatches = matches
    let kept = try MeetingAction.adding(items, to: existing)
    assert(kept.tasks.count == 3 && kept.tasks.starts(with: existing.tasks))
    assert((try? MeetingAction.adding(items, to: kept)) == nil)
    existing.tasks[0].completedAt = Date()
    assert(MeetingAction.matches(planned.title, in: existing.tasks).isEmpty)
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let brain = BrainStore(workspaceFile: WorkspaceFile(url: folder.appending(path: "workspace.json")))
    let chosen = try brain.add(title: "Style", body: "Short sentences", category: .preferences)
    _ = try brain.add(title: "Other project", body: "Private", category: .projects)
    let pending = BrainSelection(brain: brain, notes: [chosen], input: "Draft")
    let reviewed = try pending.resolve()
    assert(reviewed.contains("Short sentences") && !reviewed.contains("Private"))
    _ = try brain.update(chosen, title: "Style", body: "New text", category: .preferences)
    assert((try? pending.resolve()) == nil)
    assert(BrainNote.request("Next job", including: []) == "Next job")
    print("Local commands, task capture and reviewed priorities passed")
}
