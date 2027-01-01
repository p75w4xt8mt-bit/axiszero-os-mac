import Foundation

extension Workspace {
    func hasOpenFollowUp(for lead: Lead) -> Bool {
        personal?.tasks.contains { $0.completedAt == nil && $0.salesLeadID == lead.id } == true
    }
}

struct SalesDecision {
    let group: String
    let reason: String
    let draft: String?

    init(_ group: String, _ reason: String, draft: String? = nil) {
        self.group = group
        self.reason = reason
        self.draft = draft
    }
}

struct SalesState: Codable, Equatable {
    var pack: SalesPack? = nil
    var paused = false
    var leads: [Lead] = []
    var waitDays: Int? = nil

    func validate() throws {
        guard waitDays.map({ (1...365).contains($0) }) != false,
              pack.map({ $0.verify() }) != false else {
            throw SalesPackError.invalid
        }
        _ = try LeadCSV.export(leads)
    }
}

struct SalesPack: Codable, Equatable, Identifiable {
    var format = 1
    var id = "sales-assistant"
    var app = "0.4"
    var version = 1
    var waitDays: Int
    var introduction: String
    var followUp: String
    var asOf: String
    var samples: [Lead]
    var expected: [String]

    private static let byteLimit = 65_536
    private static let sampleLimit = 32

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case format, id, app, version, waitDays, introduction, followUp, asOf, samples, expected
    }

    private struct Key: CodingKey {
        let stringValue: String
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
        var intValue: Int? { nil }
    }

    static func read(_ data: Data) throws -> SalesPack {
        guard data.count <= byteLimit, let json = String(data: data, encoding: .utf8) else {
            throw SalesPackError.invalid
        }
        try checkJSON(json)
        return try JSONDecoder().decode(SalesPack.self, from: data)
    }

    func verify() -> Bool {
        guard let (date, calendar) = validatedSampleDate() else { return false }
        let decisions = samples.map { evaluate($0, on: date, waitDays: waitDays, calendar: calendar) }
        return decisions.map(\.group) == expected && decisions.contains { $0.group == "draft" } &&
            decisions.contains { $0.draft == nil }
    }

    func installing(in workspace: Workspace) throws -> Workspace {
        guard verify(), workspace.sales?.pack == nil || workspace.sales?.pack == self else {
            throw SalesPackError.invalid
        }
        var next = workspace
        var state = workspace.sales ?? SalesState()
        state.pack = self
        next.sales = state
        return next
    }

    func evaluate(_ lead: Lead, on date: Date, waitDays: Int) -> SalesDecision {
        evaluate(lead, on: date, waitDays: waitDays, calendar: Calendar(identifier: .gregorian))
    }

    private func evaluate(_ lead: Lead, on date: Date, waitDays: Int, calendar: Calendar) -> SalesDecision {
        guard (try? lead.validate()) != nil, (1...365).contains(waitDays) else {
            return SalesDecision("check", "Check the stage, dates and wait period.")
        }
        switch lead.stage {
        case "replied": return SalesDecision("skip", "A reply was recorded.")
        case "closed": return SalesDecision("skip", "This lead was closed.")
        case "unknown": return SalesDecision("check", "Record the current stage.")
        default: break
        }
        let client = lead.client.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = lead.project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !client.isEmpty, !project.isEmpty else {
            return SalesDecision("check", "Record the client and project.")
        }

        let today = calendar.startOfDay(for: date)
        let lastDay = max(lead.sent, lead.lastContact)
        let last = Self.day(lastDay, calendar: calendar).map { calendar.startOfDay(for: $0) }
        if !lastDay.isEmpty && last.map({ $0 <= today }) != true {
            return SalesDecision("check", "Check the contact dates.")
        }
        func render(_ template: String) -> String {
            template.replacing(#/\{client\}|\{project\}/#) { match in
                match.output == "{client}" ? client : project
            }
        }
        if lead.stage == "lead" {
            guard lead.sent.isEmpty else { return SalesDecision("check", "Check the stage against the sent date.") }
            return SalesDecision("introduce", "This lead is ready for an introduction draft.", draft: render(introduction))
        }
        guard !lead.sent.isEmpty, let last,
              let cutoff = calendar.date(byAdding: .day, value: -waitDays, to: today) else {
            return SalesDecision("check", "Record when the message was sent.")
        }
        guard last <= cutoff else { return SalesDecision("skip", "The wait period is still open.") }
        return SalesDecision("draft", "The recorded contact dates meet the wait period.", draft: render(followUp))
    }

    private static func day(_ text: String, calendar: Calendar) -> Date? {
        guard !text.isEmpty, (try? Lead(id: "date", sent: text).validate()) != nil else { return nil }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private static func validTemplate(_ text: String) -> Bool {
        guard text.utf8.count <= 1024, text.contains("{client}"), text.contains("{project}") else { return false }
        let prose = text.replacing(#/\{client\}|\{project\}/#, with: "Example")
        return validProse(prose)
    }

    // Sample text and templates are plain draft text without links, markup, or command syntax.
    private static func validProse(_ prose: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(.nonBaseCharacters)
            .union(CharacterSet(charactersIn: " \n.,!?'’‘“”–—()&-"))
        return prose.unicodeScalars.allSatisfy(allowed.contains) &&
            prose.firstMatch(of: #/[\p{L}\p{N}-]+\.\p{L}/#) == nil &&
            prose.firstMatch(of: #/(?im)^\s*(?:sudo|curl|wget|rm|sh|bash|zsh|osascript|open|python[0-9]*|node|exec|eval|git|ssh|npm|cd|ls|cat|echo|mkdir)(?:\s|$)/#) == nil
    }

    private func validatedSampleDate() -> (Date, Calendar)? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard format == 1, id == "sales-assistant", app == "0.4", version == 1,
              (1...365).contains(waitDays), Self.validTemplate(introduction), Self.validTemplate(followUp),
              let date = Self.day(asOf, calendar: calendar),
              (2...Self.sampleLimit).contains(samples.count), expected.count == samples.count,
              expected.allSatisfy({ ["draft", "skip", "check", "introduce"].contains($0) }),
              let encoded = try? JSONEncoder().encode(self), encoded.count <= Self.byteLimit,
              samples.allSatisfy({ [$0.id, $0.client, $0.project, $0.nextStep].allSatisfy(Self.validProse) }),
              (try? LeadCSV.export(samples)) != nil else { return nil }
        return (date, calendar)
    }

    // JSONDecoder accepts repeated keys. Scan the small, bounded JSON document before decoding it.
    private static func checkJSON(_ json: String) throws {
        let token = #/[ \t\r\n]*("(?:[^"\\\x00-\x1F]|\\(?:["\\\/bfnrt]|u[0-9a-fA-F]{4}))*"|[{}\[\]:,]|-?(?:0|[1-9][0-9]*))/#
            .matchingSemantics(.unicodeScalar)
        var rest = json[...]
        var objects: [Set<String>] = []
        var previous: Substring = ""
        var possibleKey: Substring = ""
        while let match = rest.prefixMatch(of: token) {
            let part = match.1
            if previous == ",", part == "}" || part == "]" { throw SalesPackError.invalid }
            if part == "{" {
                objects.append([])
                guard objects.count <= 2 else { throw SalesPackError.invalid }
            } else if part == "}" {
                guard objects.popLast() != nil else { throw SalesPackError.invalid }
            } else if part == ":" {
                guard previous == possibleKey, !objects.isEmpty,
                      let key = try? JSONDecoder().decode(String.self, from: Data(possibleKey.utf8)),
                      objects[objects.count - 1].insert(key).inserted else { throw SalesPackError.invalid }
            }
            if part.first == "\"" { possibleKey = part }
            previous = part
            rest = rest[match.range.upperBound...]
        }
        guard objects.isEmpty, rest.utf8.allSatisfy({ [9, 10, 13, 32].contains($0) }) else {
            throw SalesPackError.invalid
        }
    }
}

extension SalesPack {
    init(from decoder: Decoder) throws {
        let allFields = try decoder.container(keyedBy: Key.self)
        guard allFields.allKeys.count == CodingKeys.allCases.count else { throw SalesPackError.invalid }
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        format = try fields.decode(Int.self, forKey: .format)
        id = try fields.decode(String.self, forKey: .id)
        app = try fields.decode(String.self, forKey: .app)
        version = try fields.decode(Int.self, forKey: .version)
        waitDays = try fields.decode(Int.self, forKey: .waitDays)
        introduction = try fields.decode(String.self, forKey: .introduction)
        followUp = try fields.decode(String.self, forKey: .followUp)
        asOf = try fields.decode(String.self, forKey: .asOf)
        expected = try fields.decode([String].self, forKey: .expected)
        var rows = try fields.nestedUnkeyedContainer(forKey: .samples)
        guard let count = rows.count, count <= Self.sampleLimit else { throw SalesPackError.invalid }
        while !rows.isAtEnd {
            let row = try rows.nestedContainer(keyedBy: Key.self)
            guard row.allKeys.count == LeadCSV.header.count else { throw SalesPackError.invalid }
        }
        samples = try fields.decode([Lead].self, forKey: .samples)
        guard validatedSampleDate() != nil else { throw SalesPackError.invalid }
    }
}

enum SalesPackError: LocalizedError {
    case invalid

    var errorDescription: String? { "This file is not a supported Sales Assistant pack." }
}
