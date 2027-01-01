import Foundation

/// Empty means not recorded. Nothing here infers that a reply did or did not arrive.
struct Lead: Codable, Equatable, Identifiable {
    var id = ""
    var client = ""
    var project = ""
    var stage = "unknown"
    var sent = ""
    var lastContact = ""
    var nextStep = ""

    static let stages = ["lead", "waiting", "replied", "closed", "unknown"]

    func validate() throws {
        guard !id.isEmpty, id == id.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw LeadCSVError("id is required, with no spaces or line breaks around it.")
        }
        guard Self.stages.contains(stage) else {
            throw LeadCSVError("stage must be one of: \(Self.stages.joined(separator: ", ")).")
        }
        for (name, date) in [("sent", sent), ("lastContact", lastContact)] where !date.isEmpty {
            guard Self.isDay(date) else { throw LeadCSVError("\(name) must be a real date as YYYY-MM-DD, or empty.") }
        }
        guard !fields.contains(where: { $0.contains("\0") }) else {
            throw LeadCSVError("Text can’t contain null characters.")
        }
    }

    fileprivate var fields: [String] { [id, client, project, stage, sent, lastContact, nextStep] }

    private static func isDay(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 10, bytes.enumerated().allSatisfy({ index, byte in
            index == 4 || index == 7 ? byte == UInt8(ascii: "-") : (48...57).contains(byte)
        }) else { return false }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        let (year, month, day) = (parts[0], parts[1], parts[2])
        guard year > 0, (1...12).contains(month) else { return false }
        let leap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
        return (1...[31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]).contains(day)
    }
}

struct LeadCSVError: LocalizedError, Equatable {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// UTF-8 CSV with the header `id,client,project,stage,sent,lastContact,nextStep`.
///
/// - Up to 500 records and 1 MB. CRLF or LF rows. Quote fields holding commas, quotes or line breaks; double inner quotes.
/// - `id` is required and unique. An empty `stage` reads as `unknown`. Dates are `YYYY-MM-DD` or empty.
/// - So spreadsheets don't run text as a formula, export puts `'` before a field that starts with `= + - @`,
///   a tab or a line break. Import removes that one `'`, so exported text comes back unchanged.
enum LeadCSV {
    static let header = ["id", "client", "project", "stage", "sent", "lastContact", "nextStep"]
    static let recordLimit = 500
    static let byteLimit = 1_048_576

    static func parse(_ data: Data) throws -> [Lead] {
        try checkSize(data)
        guard var text = String(bytes: data, encoding: .utf8) else {
            throw LeadCSVError("The file isn’t valid UTF-8. Save it as CSV UTF-8 and try again.")
        }
        if text.unicodeScalars.first == "\u{FEFF}" { text.unicodeScalars.removeFirst() }
        var rows = try rows(text)
        guard !rows.isEmpty, rows.removeFirst() == header else {
            throw LeadCSVError("The first row must be exactly: \(header.joined(separator: ","))")
        }
        try checkCount(rows.count)
        var seen = Set<String>()
        return try rows.enumerated().map { index, row in
            // Numbered as a spreadsheet shows it: the header is row 1.
            let number = index + 2
            guard row.count == header.count else {
                throw LeadCSVError("Row \(number) has \(row.count) fields. Expected \(header.count).")
            }
            let f = row.map(unguarded)
            let lead = Lead(id: f[0], client: f[1], project: f[2], stage: f[3].isEmpty ? "unknown" : f[3],
                            sent: f[4], lastContact: f[5], nextStep: f[6])
            try check(lead, row: number, seen: &seen)
            return lead
        }
    }

    static func export(_ leads: [Lead]) throws -> Data {
        try checkCount(leads.count)
        var seen = Set<String>()
        var text = header.joined(separator: ",") + "\r\n"
        for (index, lead) in leads.enumerated() {
            try check(lead, row: index + 2, seen: &seen)
            text += lead.fields.map { "\"" + guarded($0).replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\"" }
                .joined(separator: ",") + "\r\n"
        }
        let data = Data(text.utf8)
        try checkSize(data)
        return data
    }

    private static func checkSize(_ data: Data) throws {
        guard data.count <= byteLimit else { throw LeadCSVError("The CSV is larger than 1 MB. Split it and try again.") }
    }

    private static func checkCount(_ count: Int) throws {
        guard count <= recordLimit else { throw LeadCSVError("The CSV has more than \(recordLimit) records.") }
    }

    private static func check(_ lead: Lead, row: Int, seen: inout Set<String>) throws {
        do { try lead.validate() }
        catch let error as LeadCSVError { throw LeadCSVError("Row \(row): \(error.errorDescription ?? "invalid record.")") }
        guard seen.insert(lead.id).inserted else { throw LeadCSVError("Row \(row) repeats an earlier id.") }
    }

    private static let formulaStarts: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r", "\n", "＝", "＋", "－", "＠"]

    /// True for a formula start, including one already behind apostrophes, so escaping stays reversible.
    private static func looksLikeFormula(_ text: some StringProtocol) -> Bool {
        text.unicodeScalars.first { $0 != "'" }.map(formulaStarts.contains) == true
    }

    private static func guarded(_ text: String) -> String {
        looksLikeFormula(text) ? "'" + text : text
    }

    private static func unguarded(_ text: String) -> String {
        guard text.unicodeScalars.first == "'", looksLikeFormula(text) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.dropFirst()))
    }

    // Scans scalars, not Characters: Swift treats CRLF as one Character.
    private static func rows(_ text: String) throws -> [[String]] {
        enum State { case start, plain, quoted, closed }
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var state = State.start
        var carriage = false
        func malformed(_ problem: String) -> LeadCSVError { LeadCSVError("Row \(rows.count + 1): \(problem)") }
        func endField() {
            row.append(String(field))
            field = .init()
            state = .start
        }
        func endRow() throws {
            // A completely empty line is not a record.
            if row.isEmpty && state == .start { return }
            endField()
            rows.append(row)
            row = []
            // Stops a file of tiny rows early. One extra for the header, one to report the overflow.
            if rows.count > recordLimit + 1 { try checkCount(rows.count) }
        }

        for scalar in text.unicodeScalars {
            if carriage {
                guard scalar == "\n" else { throw malformed("a line ends with a bare carriage return.") }
                carriage = false
                try endRow()
                continue
            }
            if state == .quoted {
                if scalar == "\"" { state = .closed } else { field.append(scalar) }
                continue
            }
            switch scalar {
            case ",": endField()
            case "\r": carriage = true
            case "\n": try endRow()
            case "\"" where state == .start: state = .quoted
            case "\"" where state == .closed:
                field.append(scalar)
                state = .quoted
            case "\"": throw malformed("put quotes around the whole field and double the quotes inside it.")
            default:
                guard state != .closed else { throw malformed("text follows a closing quote.") }
                field.append(scalar)
                state = .plain
            }
        }
        guard state != .quoted else { throw malformed("a quoted field is never closed.") }
        guard !carriage else { throw malformed("a line ends with a bare carriage return.") }
        // A trailing comma leaves an empty last field.
        if !row.isEmpty || state != .start { try endRow() }
        return rows
    }
}
