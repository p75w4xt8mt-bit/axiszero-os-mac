import Foundation

func checkSpecialistDrafts() throws {
    let text = #"[{"title":"Send quote","owner":" Ana ","when":"Friday","selected":true},{"title":"  send  QUOTE ","owner":"Lee","keptMatches":true},{"title":"Other"}]"#
    guard case .notes(var items) = try SpecialistDraft.parse(text, role: .notes, first: "Notes") else { fatalError() }
    assert(items.allSatisfy { !$0.selected && $0.due == nil && $0.keptMatches.isEmpty })
    let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
    let correction = MeetingAction.correction("Move the second one to Friday.", now: now)
    assert(correction?.index == 1 && correction?.planned.day == 1 && correction?.planned.year == 2027)
    assert(MeetingAction.correction("Move the first one to Friday and send.", now: now) == nil)
    items[0].selected = true
    items[0].planned = correction!.planned
    items[1].selected = true
    items[1].owner = " Lee Chen "
    items[1].due = correction!.planned
    assert((try? MeetingAction.adding(items, to: PersonalDay())) == nil)
    let matches = MeetingAction.matches(items[1].title, in: [], earlier: items[..<1])
    assert(matches == [.selected(1, "Send quote", "Ana")])
    items[1].keptMatches = matches
    let saved = try MeetingAction.adding(items, to: PersonalDay())
    assert(saved.tasks.map(\.title) == ["Send quote", "send  QUOTE"])
    assert(saved.tasks.map(\.owner) == ["Ana", "Lee Chen"] && saved.tasks[0].id != saved.tasks[1].id)
    assert(saved.tasks[0].planned == correction?.planned && saved.tasks[1].due == correction?.planned)
    var workspace = Workspace()
    workspace.personal = saved
    let reopened = try WorkspaceFile.decode(JSONEncoder().encode(workspace))
    assert(reopened.version == 8 && reopened.personal == saved)
    assert((try? MeetingAction.adding(items, to: saved)) == nil)
    items[0].owner = "Sam"
    assert((try? MeetingAction.adding(items, to: PersonalDay())) == nil)
    items[1].selected = false
    let skipped = try MeetingAction.adding(items, to: PersonalDay())
    assert(skipped.tasks.count == 1 && items[1].keptMatches.isEmpty)
    items[1].selected = true
    items[1].title = "Send invoice"
    items[1].owner = "  "
    let renamed = try MeetingAction.adding(items, to: PersonalDay())
    assert(renamed.tasks.count == 2 && renamed.tasks[1].owner == nil)
    items[1].owner = "Bad\nOwner"
    assert((try? MeetingAction.adding(items, to: PersonalDay())) == nil)
    items[1].selected = false
    items[0].title = " "
    assert((try? MeetingAction.adding(items, to: PersonalDay())) == nil)
    assert((try? SpecialistDraft.parse(#"[{"title":"Test","owner":"A\u0000B"}]"#, role: .notes, first: "Notes")) == nil)
    let sources = #"{"first":"12 months","second":"6 months","comparison":"A lasts longer.","questions":"What does it cost?"}"#
    _ = try SpecialistDraft.parse(sources, role: .research, first: "A lasts 12 months", second: "B lasts 6 months")
    assert((try? SpecialistDraft.parse(sources, role: .research, first: "12 months", second: "7 months")) == nil)
    let email = #"{"summary":"A request","reply":"Hire an email assistant."}"#
    guard case .email(_, let reply) = try SpecialistDraft.parse(email, role: .email, first: "Request") else { fatalError() }
    assert(reply == "Hire an email assistant.")
    for role in Specialist.allCases {
        assert((try? SpecialistDraft.parse("approved", role: role, first: "")) == nil)
    }
    print("Specialist drafts, evidence, owner persistence, date correction and duplicate review checks passed")
}
