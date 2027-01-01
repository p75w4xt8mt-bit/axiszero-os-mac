import Foundation

func checkLeadCSV() throws {
    let header = "id,client,project,stage,sent,lastContact,nextStep"
    func data(_ rows: String...) -> Data { Data(([header] + rows).joined(separator: "\r\n").utf8) }
    func reject(_ input: Data, _ expected: String) {
        do {
            _ = try LeadCSV.parse(input)
            preconditionFailure("Accepted: \(expected)")
        } catch {
            precondition(error.localizedDescription.contains(expected), error.localizedDescription)
        }
    }

    let leads = [
        Lead(id: "1", client: "Client, A", project: "The \"first\" one", stage: "waiting", nextStep: "line\r\nbreak\nhere"),
        Lead(id: "2", client: "Zoë 東京", stage: "replied", sent: "2028-02-29", lastContact: "2028-03-01"),
        Lead(id: "3"),
    ]
    let exported = try LeadCSV.export(leads)
    precondition(exported.starts(with: Data((header + "\r\n").utf8)))
    let restored = try LeadCSV.parse(exported)
    precondition(restored == leads)
    let empty = try LeadCSV.parse(LeadCSV.export([]))
    precondition(empty.isEmpty)

    // Missing status and a missing date stay missing.
    let sparse = try LeadCSV.parse(data("a,,,,,,", "b,,,waiting,,,", ""))
    precondition(sparse.map(\.stage) == ["unknown", "waiting"] && sparse.allSatisfy { $0.sent.isEmpty && $0.lastContact.isEmpty })
    let lf = try LeadCSV.parse(Data("\u{FEFF}\(header)\na,b,c,lead,,,\"\"".utf8))
    precondition(lf == [Lead(id: "a", client: "b", project: "c", stage: "lead")])

    for value in ["=1+1", "+1", "-1", "@A1", "\tx", "\r\nx", "\n=1", "＝1", "'=1", "''-1", "'plain", "'", "a=1"] {
        let lead = Lead(id: value.trimmingCharacters(in: .whitespacesAndNewlines) == value ? value : "x",
                        client: value, project: value, nextStep: value)
        let output = try LeadCSV.export([lead])
        // Every exported cell starts with a harmless character.
        let cell = String(decoding: output, as: UTF8.self)
        if let first = value.unicodeScalars.first, "=+-@\t\r\n＝".unicodeScalars.contains(first) {
            precondition(cell.contains("\"'" + value + "\""), value)
        }
        let back = try LeadCSV.parse(output)
        precondition(back == [lead], value)
    }
    let guardedID = String(decoding: try LeadCSV.export([Lead(id: "=1")]), as: UTF8.self)
    precondition(guardedID.contains("\"'=1\""))

    reject(Data(), "first row")
    reject(Data("id,client\r\n".utf8), "first row")
    reject(Data(header.uppercased().utf8), "first row")
    reject(Data([0xFF, 0xFE, 0x41]), "UTF-8")
    reject(data("a,b"), "Row 2 has 2 fields")
    reject(data("a,,,,,,,"), "has 8 fields")
    reject(data("a,\"b,,,,,"), "never closed")
    reject(data("a,\"b\"c,,,,,"), "closing quote")
    reject(data("a,b\"c,,,,,"), "double the quotes")
    reject(Data("\(header)\ra,,,,,,".utf8), "carriage return")
    reject(data(",,,,,,"), "id is required")
    reject(data(" a,,,,,,"), "id is required")
    reject(data("a,,,,,,", "a,,,,,,"), "Row 3 repeats")
    reject(data("a,,,Waiting,,,"), "stage must be")
    for date in ["2027-02-29", "2027-13-01", "2027-1-01", "01/02/2027", "+027-01-01", "0000-01-01"] {
        reject(data("a,,,,\(date),,"), "sent must be")
        reject(data("a,,,,,\(date),"), "lastContact must be")
    }
    reject(data("a,\u{0},,,,,"), "null")

    let most = (0..<LeadCSV.recordLimit).map { Lead(id: String($0)) }
    let full = try LeadCSV.parse(LeadCSV.export(most))
    precondition(full == most)
    reject(data((0...LeadCSV.recordLimit).map { "\($0),,,,,," }.joined(separator: "\n")), "more than 500")
    reject(Data(count: LeadCSV.byteLimit + 1), "1 MB")
    for bad in [most + [Lead(id: "over")], [Lead(id: "a"), Lead(id: "a")], [Lead()],
                [Lead(id: "a", nextStep: String(repeating: "x", count: LeadCSV.byteLimit))]] {
        do {
            _ = try LeadCSV.export(bad)
            preconditionFailure("Exported invalid leads")
        } catch is LeadCSVError {}
    }
    let coded = try JSONDecoder().decode([Lead].self, from: JSONEncoder().encode(leads))
    precondition(coded == leads)
    print("Lead CSV roundtrip, malformed input, limits, duplicates and formula checks passed")
}
