import Foundation

func checkBrain() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    try files.createDirectory(at: folder, withIntermediateDirectories: false)
    let file = WorkspaceFile(url: folder.appending(path: "local/workspace.json"))
    let brain = BrainStore(workspaceFile: file)

    func rejects(_ operation: () throws -> Void, matching expected: BrainError? = nil) {
        do {
            try operation()
            preconditionFailure("Accepted unsafe, invalid or stale Brain input")
        } catch {
            if let expected { precondition(error as? BrainError == expected, "\(error)") }
        }
    }

    let empty = try brain.snapshot()
    precondition(empty.notes.isEmpty && !files.fileExists(atPath: brain.directory.path))
    let day = Date(timeIntervalSinceReferenceDate: 700_000_000)
    let quote = try brain.add(title: "Quote", body: "Café pricing\n\n- Review terms", category: .projects, date: day)
    let single = try brain.snapshot()
    precondition(single.summary.hasSuffix("0 tasks · 1 note · 0 sales records"))
    let choice = try brain.add(title: "Quote", body: "Choose supplier", category: .decisions, date: day)
    precondition(quote.id != choice.id && BrainCategory.allCases.count == 7)
    let matches = try brain.search("quote cafe", category: .projects)
    precondition(matches == [quote])
    let changed = try brain.update(quote, title: "Quote draft", body: quote.body, category: .knowledge)
    precondition(changed.id == quote.id && changed.date == day)
    rejects({ try brain.delete(quote) }, matching: .stale)
    let noteURL = brain.directory.appending(path: changed.filename)
    try (changed.markdown + Data("\nFrom another editor".utf8)).write(to: noteURL)
    rejects({ try brain.update(changed, title: "Lost edit", body: "Oops", category: .daily) }, matching: .stale)
    let edited = try brain.search("another editor").first!
    precondition(edited.id == changed.id)

    let export = folder.appending(path: "selected.md")
    rejects({ try brain.export(changed, to: export) }, matching: .stale)
    try brain.export(edited, to: export)
    let permissions = try files.attributesOfItem(atPath: export.path)[.posixPermissions] as? Int
    precondition(permissions == 0o600)
    rejects { try brain.export(choice, to: export) }
    let native = try brain.previewImport(from: export)
    precondition(native.title == edited.title && native.body == edited.body && native.category == edited.category && native.date == day)
    let imported = try brain.importNote(native)
    precondition(imported.id != edited.id && imported.body == edited.body)

    let plain = folder.appending(path: "input.markdown")
    try Data("# Decision\r\nUse the quote.\n<script>example</script>".utf8).write(to: plain)
    let preview = try brain.previewImport(from: plain)
    precondition(preview.title == "Decision" && preview.body == "Use the quote.\n<script>example</script>")
    for data in [Data([0xff, 0xfe, 0x00]), Data("# Title only\n".utf8), Data(count: BrainNote.byteLimit + 1)] {
        try data.write(to: plain)
        rejects { _ = try brain.previewImport(from: plain) }
    }

    let link = folder.appending(path: "link.md")
    try files.createSymbolicLink(at: link, withDestinationURL: export)
    rejects({ _ = try brain.previewImport(from: link) }, matching: .unsafePath)
    rejects({ try brain.export(edited, to: link) }, matching: .unsafePath)
    let linkedFolder = folder.appending(path: "linked-folder")
    try files.createSymbolicLink(at: linkedFolder, withDestinationURL: folder)
    rejects({ _ = try brain.previewImport(from: linkedFolder.appending(path: "selected.md")) }, matching: .unsafePath)
    let fakeNote = brain.directory.appending(path: UUID().uuidString.lowercased() + ".md")
    try files.createSymbolicLink(at: fakeNote, withDestinationURL: export)
    rejects({ _ = try brain.notes() }, matching: .unsafePath)
    try files.removeItem(at: fakeNote)
    let linkedWorkspace = WorkspaceFile(url: folder.appending(path: "linked-workspace.json"))
    try files.createSymbolicLink(at: linkedWorkspace.url, withDestinationURL: file.url)
    rejects({ _ = try linkedWorkspace.load() }, matching: .unsafePath)
    rejects({ try brain.backup(to: folder.appending(path: "local/Workspace.json")) }, matching: .unsafePath)

    let packed = HiringDecision.approve(PlannerPreview(pack: try FocusPack.read(URL(filePath: "Examples/Focus Blocks.json"))).verify())
        .applying(to: Workspace())!
    var workspace = Workspace()
    var formats = [workspace, packed]
    workspace.personal = PersonalDay(tasks: [DayTask(title: "Review quote")], memory: AssistantMemory(focus: .morning))
    formats.append(workspace)
    workspace.personal?.tasks[0].due = TaskDay(day)
    workspace.personal?.tasks[0].dueMinute = 720
    formats.append(workspace)
    workspace = workspace.changing(.email, to: .active)!
    formats.append(workspace)
    workspace.routinePrompts = [RoutinePrompt(acknowledged: day)]
    formats.append(workspace)
    workspace.sales = SalesState(leads: [Lead(id: "1", client: "Example")])
    formats.append(workspace)
    workspace.personal?.tasks[0].brainNoteID = choice.id
    formats.append(workspace)
    precondition(formats.map(\.version) == Array(1...8))
    let linkedJSON = try JSONEncoder().encode(workspace)
    precondition(!String(decoding: linkedJSON, as: UTF8.self).contains(choice.body))
    var mislabeled = workspace
    mislabeled.version = 7
    rejects { try mislabeled.validate() }
    workspace.personal?.tasks[0].brainNoteID = nil
    precondition(workspace.version == 7)

    workspace.personal?.tasks[0].owner = "Alex"
    precondition(workspace.version == 8)
    formats.append(workspace)
    workspace.personal?.tasks[0].brainNoteID = choice.id
    formats.append(workspace)

    let backup = folder.appending(path: "backup.json")
    for format in formats {
        try file.save(format, replacing: file.load())
        try brain.backup(to: backup)
        let original = try brain.snapshot()
        let reviewed = try brain.previewRestore(from: backup)
        if format.version == 7 {
            precondition(reviewed.summary.contains("· 1 task ·") && reviewed.summary.hasSuffix("· 1 sales record"))
        }
        precondition(original == reviewed && original.workspace == format && original.notes.count == 3)
        try brain.restore(empty, replacing: original)
        try brain.restore(reviewed, replacing: brain.snapshot())
        let reopened = try brain.snapshot()
        precondition(reopened == original)
        if format != formats.last { try files.removeItem(at: backup) }
    }
    rejects { try brain.backup(to: backup) }
    let saved = try brain.snapshot()
    let archived = try Data(contentsOf: backup)
    let invalid = folder.appending(path: "invalid.json")
    var json = try JSONSerialization.jsonObject(with: archived) as! [String: Any]
    let validJSON = json
    json["version"] = 42
    try JSONSerialization.data(withJSONObject: json).write(to: invalid)
    rejects({ _ = try brain.previewRestore(from: invalid) }, matching: .unsupportedBackup)
    for notes in [["../../outside.md"], Array(repeating: (validJSON["notes"] as! [String])[0], count: 2)] {
        json = validJSON
        json["notes"] = notes
        try JSONSerialization.data(withJSONObject: json).write(to: invalid)
        rejects { _ = try brain.previewRestore(from: invalid) }
    }
    try Data("{\"version\":1,\"workspace\":{}}".utf8).write(to: invalid)
    rejects({ _ = try brain.previewRestore(from: invalid) }, matching: .invalidBackup)

    try brain.delete(choice)
    rejects({ try brain.restore(empty, replacing: saved) }, matching: .stale)
    rejects({ try brain.clear(replacing: saved.notes) }, matching: .stale)
    let beforeRestore = try brain.snapshot()
    precondition(beforeRestore.workspace.personal?.tasks.first?.brainNoteID == choice.id)
    precondition(!beforeRestore.notes.contains { $0.id == choice.id })
    try brain.restore(saved, replacing: beforeRestore)
    let recovery = try brain.previewRestore(from: brain.recoveryCopyURL)
    precondition(recovery == beforeRestore)

    // Interrupt after parts of both stores changed, then reopen through the normal Workspace entry point.
    let pending = file.url.deletingLastPathComponent().appending(path: ".axiszero-restore-pending.json")
    let pretty = JSONEncoder()
    pretty.outputFormatting = [.prettyPrinted]
    let originalWorkspace = try pretty.encode(saved.workspace)
    var interrupted = validJSON
    interrupted["originalWorkspace"] = originalWorkspace.base64EncodedString()
    let journal = try JSONSerialization.data(withJSONObject: interrupted)
    try journal.write(to: pending)
    try files.removeItem(at: noteURL)
    let foreign = try BrainNote(id: UUID(), title: "Replacement", body: "Interrupted", category: .daily, date: day)
    let foreignURL = brain.directory.appending(path: foreign.filename)
    try foreign.markdown.write(to: foreignURL)
    try JSONEncoder().encode(Workspace()).write(to: file.url)
    let reopened = try file.load()
    let rolledBack = try brain.snapshot()
    let recoveredBytes = try Data(contentsOf: file.url)
    precondition(reopened == saved.workspace && rolledBack == saved && recoveredBytes == originalWorkspace)
    precondition(!files.fileExists(atPath: pending.path) && !files.fileExists(atPath: foreignURL.path))

    // If rollback encounters an unsafe path, keep the journal for the next open.
    try archived.write(to: pending)
    try files.removeItem(at: noteURL)
    try files.createSymbolicLink(at: noteURL, withDestinationURL: export)
    rejects({ _ = try file.load() }, matching: .unsafePath)
    precondition(files.fileExists(atPath: pending.path))
    try files.removeItem(at: noteURL)
    let retried = try brain.snapshot()
    precondition(retried == saved)

    try brain.clear(replacing: saved.notes)
    let cleared = try brain.snapshot()
    precondition(cleared.notes.isEmpty && cleared.workspace == saved.workspace)
    try checkBrainRepair()
    print("Brain Markdown, task links, stale edits, safe import/export, formats 1–8, repair and interrupted restore checks passed")
}

private func checkBrainRepair() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    try files.createDirectory(at: folder, withIntermediateDirectories: false)
    let file = WorkspaceFile(url: folder.appending(path: "local/workspace.json"))
    let brain = BrainStore(workspaceFile: file)
    let backup = folder.appending(path: "backup.json")
    let pending = file.url.deletingLastPathComponent().appending(path: ".axiszero-restore-pending.json")

    func rejects(_ operation: () throws -> Void, with expected: BrainError) {
        do {
            try operation()
            preconditionFailure("Accepted unexpected Brain repair input")
        } catch {
            precondition(error as? BrainError == expected, "\(error)")
        }
    }

    let healthy = Workspace(names: Names(workspace: "Test workspace", assistant: "Nova"))
    try file.save(healthy, replacing: Workspace())
    let note = try brain.add(title: "Decision", body: "Example", category: .decisions)
    let noteURL = brain.directory.appending(path: note.filename)
    let expected = try brain.snapshot()
    try brain.backup(to: backup)
    rejects({ _ = try brain.previewRepair(from: backup) }, with: .repairNotNeeded)
    try file.save(Workspace(), replacing: healthy)
    try brain.restore(expected, replacing: brain.snapshot())
    let previousRecovery = try Data(contentsOf: brain.recoveryCopyURL)

    let malformedWorkspace = Data("{\"incomplete\":".utf8)
    let unreadableNote = Data([0xff, 0x00, 0x10])
    let changedNote = Data([0xff, 0x00, 0x11])
    let manual = brain.directory.appending(path: "Ordinary note.md")
    let manualBytes = Data("# Imported outside the app\n".utf8)
    try malformedWorkspace.write(to: file.url)
    try unreadableNote.write(to: noteURL)
    try manualBytes.write(to: manual)
    let first = try brain.previewRepair(from: backup)
    precondition(first.workspaceUnreadable && first.currentNoteCount == 2 && first.unreadableNoteCount == 2)
    precondition(first.backup == expected)
    try changedNote.write(to: noteURL)
    rejects({ _ = try brain.repair(first) }, with: .stale)
    precondition(!files.fileExists(atPath: pending.path))

    // Model interruption after valid replacement files land but before the journal's commit rename.
    let journal: [String: Any] = ["version": 2, "files": [
        "workspace": malformedWorkspace.base64EncodedString(),
        "notes": [note.filename: changedNote.base64EncodedString(), manual.lastPathComponent: manualBytes.base64EncodedString()]
    ]]
    try JSONSerialization.data(withJSONObject: journal).write(to: pending)
    try JSONEncoder().encode(healthy).write(to: file.url)
    try note.markdown.write(to: noteURL)
    try files.removeItem(at: manual)
    try brain.recover()
    let revertedWorkspace = try Data(contentsOf: file.url)
    let revertedNote = try Data(contentsOf: noteURL)
    let revertedManual = try Data(contentsOf: manual)
    let untouchedRecovery = try Data(contentsOf: brain.recoveryCopyURL)
    precondition(revertedWorkspace == malformedWorkspace && revertedNote == changedNote && revertedManual == manualBytes)
    precondition(previousRecovery == untouchedRecovery && !files.fileExists(atPath: pending.path))

    let link = brain.directory.appending(path: "unsafe.md")
    try files.createSymbolicLink(at: link, withDestinationURL: backup)
    rejects({ _ = try brain.previewRepair(from: backup) }, with: .unsafePath)
    try files.removeItem(at: link)
    let approved = try brain.previewRepair(from: backup)
    try files.removeItem(at: file.url)
    try files.createSymbolicLink(at: file.url, withDestinationURL: backup)
    rejects({ _ = try brain.repair(approved) }, with: .unsafePath)
    try files.removeItem(at: file.url)
    try malformedWorkspace.write(to: file.url)

    let copy = try brain.repair(approved)
    let result = try brain.snapshot()
    let copied = try JSONSerialization.jsonObject(with: Data(contentsOf: copy)) as! NSDictionary
    let expectedJournal = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: journal)) as! NSDictionary
    let retainedRecovery = try Data(contentsOf: brain.recoveryCopyURL)
    precondition(result == expected && copied == expectedJournal && retainedRecovery == previousRecovery)
    precondition(!files.fileExists(atPath: pending.path))

    // A journal with a path outside Brain is rejected before touching either store.
    let unsafe: [String: Any] = ["version": 2, "files": ["notes": ["../outside.md": "YQ=="]]]
    try JSONSerialization.data(withJSONObject: unsafe).write(to: pending)
    rejects({ _ = try file.load() }, with: .unsafePath)
    precondition(files.fileExists(atPath: pending.path))
    let unchanged = try Data(contentsOf: noteURL)
    precondition(unchanged == note.markdown)
    try files.removeItem(at: pending)

    // Valid workspace, unreadable notes only.
    try unreadableNote.write(to: noteURL)
    let noteRepair = try brain.previewRepair(from: backup)
    precondition(!noteRepair.workspaceUnreadable && noteRepair.unreadableNoteCount == 1)
    _ = try brain.repair(noteRepair)
    let repaired = try brain.snapshot()
    precondition(repaired == expected)
}
