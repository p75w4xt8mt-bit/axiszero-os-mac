import Foundation

func checkSalesPack() throws {
    let waiting = Lead(id: "1", client: "Sample Client", project: "Sample Project", stage: "waiting",
                       sent: "2025-03-05", lastContact: "2025-03-07")
    let closed = Lead(id: "2", stage: "closed")
    let pack = SalesPack(waitDays: 5, introduction: "Hi {client}, I would like to discuss {project}.",
                         followUp: "Hi {client}, I am following up on {project}.", asOf: "2025-03-12",
                         samples: [waiting, closed], expected: ["draft", "skip"])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let encoded = try encoder.encode(pack)
    let imported = try SalesPack.read(encoded)
    precondition(imported == pack && imported.verify())
    var mismatch = pack
    mismatch.expected = ["skip", "draft"]
    precondition(!mismatch.verify())
    var previousState = Workspace()
    previousState.sales = SalesState(paused: true, leads: [waiting], waitDays: 7)
    let installed = try pack.installing(in: previousState)
    let repeated = try pack.installing(in: installed)
    precondition(repeated.sales == SalesState(pack: pack, paused: true, leads: [waiting], waitDays: 7))
    precondition((try? mismatch.installing(in: previousState)) == nil)
    var changed = pack
    changed.waitDays = 4
    precondition(changed.verify() && (try? changed.installing(in: installed)) == nil)

    let calendar = Calendar(identifier: .gregorian)
    let today = calendar.date(from: DateComponents(year: 2025, month: 3, day: 12, hour: 0))!
    func result(stage: String = "waiting", sent: String = "2025-03-05",
                contacted: String = "2025-03-07", wait: Int = 5) -> SalesDecision {
        var lead = waiting
        lead.stage = stage
        lead.sent = sent
        lead.lastContact = contacted
        return pack.evaluate(lead, on: today, waitDays: wait)
    }
    precondition(result().draft == "Hi Sample Client, I am following up on Sample Project.")
    precondition(result(wait: 6).group == "skip")
    precondition(result(sent: "2025-03-11").group == "skip")
    precondition(result(sent: "").group == "check")
    precondition(result(sent: "2025-02-29").group == "check")
    precondition(result(contacted: "2025-03-13").group == "check")
    precondition(result(stage: "unknown").group == "check")
    precondition(result(stage: "replied").group == "skip" && result(stage: "replied").draft == nil)
    precondition(result(stage: "lead", sent: "").draft == "Hi Sample Client, I would like to discuss Sample Project.")
    var missingClient = waiting
    missingClient.client = " "
    precondition(pack.evaluate(missingClient, on: today, waitDays: 5).group == "check")

    func reject(_ data: Data) {
        do {
            _ = try SalesPack.read(data)
            preconditionFailure("Loaded invalid Sales Assistant pack")
        } catch {}
    }

    let json = String(decoding: encoded, as: UTF8.self)
    reject(Data(("{\"version\":1," + json.dropFirst()).utf8))
    reject(Data(json.replacingOccurrences(of: "\"id\":\"1\"", with: #"\"id\":\"1\",\"\\u0069d\":\"1\""#).utf8))
    reject(Data(json.replacingOccurrences(of: "\"id\":\"1\"", with: #"\"id\":\"1\",\"command\":\"echo hello\""#).utf8))
    reject(Data((json.dropLast() + ",}").utf8))
    reject(Data(json.replacingOccurrences(of: "\"version\":1", with: "\"version\":1.0").utf8))
    reject(Data(count: 65_537))
    for template in ["See https://example.test, {client}, about {project}.",
                     "Open example.test, {client}, about {project}.",
                     "echo {client} {project}", "Hi {client}, about {unknown}.",
                     String(repeating: "x", count: 1024) + "{client}{project}"] {
        var invalid = pack
        invalid.followUp = template
        reject(try encoder.encode(invalid))
    }
    for change in [\SalesPack.format, \SalesPack.version, \SalesPack.waitDays] {
        var invalid = pack
        invalid[keyPath: change] = 0
        reject(try encoder.encode(invalid))
    }

    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = WorkspaceFile(url: directory.appending(path: "workspace.json"))
    var prior = Workspace().changing(.email, to: .active)!
    prior.routinePrompts = [RoutinePrompt(acknowledged: today)]
    precondition(prior.version == 6)
    try file.save(prior, replacing: Workspace())
    var saved = prior
    saved.sales = SalesState(pack: pack, paused: true, leads: [waiting], waitDays: 6)
    precondition(saved.version == 7)
    try file.save(saved, replacing: prior)
    let restored = try file.load()
    precondition(restored == saved)
    var retained = restored
    retained.sales?.pack = nil
    try file.save(retained, replacing: restored)
    let reopened = try file.load()
    precondition(reopened == retained && reopened.sales?.leads == [waiting])
    var cleared = reopened
    cleared.sales = nil
    precondition(cleared == prior)
    var linked = Workspace()
    linked.personal = PersonalDay(tasks: [DayTask(title: "Changed title", salesLeadID: waiting.id)])
    var renamed = waiting
    renamed.client = "New name"
    precondition(linked.version == 7 && linked.hasOpenFollowUp(for: renamed) && !linked.hasOpenFollowUp(for: closed))
    linked.personal?.tasks[0].completedAt = today
    precondition(!linked.hasOpenFollowUp(for: waiting))

    for invalid in [SalesState(pack: mismatch), SalesState(leads: [waiting, waiting]),
                    SalesState(waitDays: 366),
                    SalesState(leads: (0...LeadCSV.recordLimit).map { Lead(id: String($0)) }),
                    SalesState(leads: [Lead(id: "big", nextStep: String(repeating: "x", count: LeadCSV.byteLimit))])] {
        var corrupt = retained
        corrupt.sales = invalid
        try encoder.encode(corrupt).write(to: file.url)
        do {
            _ = try file.load()
            preconditionFailure("Loaded invalid sales state")
        } catch {}
    }
    print("Sales pack schema, local-day decisions, and workspace persistence checks passed")
}
