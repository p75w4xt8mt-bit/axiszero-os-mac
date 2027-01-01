import Foundation

func checkSetup() {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = WorkspaceFile(url: directory.appending(path: "workspace.json"))
    var workspace = Workspace()
    var disk = workspace
    // Save, then reload as a relaunch would.
    func relaunch() {
        try! file.save(workspace, replacing: disk)
        disk = try! file.load()
        precondition(disk == workspace)
    }

    precondition(Names(workspace: "  ", assistant: "\n").resolved == Names())
    precondition(Names(workspace: " Studio ", assistant: "").resolved == Names(workspace: "Studio", assistant: "Nova"))

    // Initial: open, type, close while editing, cancel, resume.
    workspace.editDraft(Names(workspace: "Studio ", assistant: String(repeating: "a", count: 60)))
    precondition(workspace.draft!.assistant.count == Names.limit)
    relaunch()
    workspace.leaveSetup()
    relaunch()
    precondition(workspace.setupComplete && workspace.names == Names() && workspace.draft != nil)
    precondition(workspace.draft!.workspace == "Studio ")

    // Leaving first run untouched leaves no draft, so the app offers Edit setup.
    var untouched = Workspace()
    untouched.editDraft(Names(workspace: "Different"))
    precondition(untouched.hasChanges)
    untouched.editDraft(untouched.names)
    precondition(!untouched.hasChanges)
    untouched.leaveSetup()
    precondition(untouched.setupComplete && untouched.draft == nil)

    // A failed save changes nothing on disk, and the same leave succeeds on retry.
    var left = workspace
    left.editDraft(Names(workspace: "Retried"))
    left.leaveSetup()
    try! FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
    precondition((try? file.save(left, replacing: disk)) == nil)
    try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    precondition((try! file.load()) == disk)
    try! file.save(left, replacing: disk)
    disk = left
    workspace = left

    workspace.editDraft(Names(workspace: " Studio ", assistant: ""))
    workspace.saveSetup()
    relaunch()
    precondition(workspace.setupComplete && workspace.draft == nil)
    precondition(workspace.names == Names(workspace: "Studio", assistant: "Nova"))

    // Edit: an untouched cancel leaves no draft; a changed one keeps it without applying it.
    workspace.editDraft(workspace.names)
    workspace.leaveSetup()
    precondition(workspace.draft == nil)
    workspace.editDraft(Names(workspace: "Loft", assistant: "Lyra"))
    workspace.leaveSetup()
    relaunch()
    precondition(workspace.setupComplete && workspace.names.workspace == "Studio")
    precondition(workspace.draft == Names(workspace: "Loft", assistant: "Lyra"))
    print("Setup names and recovery checks passed")
}
