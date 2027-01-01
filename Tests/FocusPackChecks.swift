import Darwin
import Foundation

func checkFocusPack() throws {
    let example = URL(fileURLWithPath: "Examples/Focus Blocks.json")
    let pack = try FocusPack.read(example)
    precondition(pack.version == 1 && pack.minutes == 45 && pack.expectedStart == 600 && pack.verify())
    let original = try String(contentsOf: example, encoding: .utf8)
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "focus.json")

    let encoded = try JSONEncoder().encode(pack)
    let decoded = try JSONDecoder().decode(FocusPack.self, from: encoded)
    try encoded.write(to: file)
    let reread = try FocusPack.read(file)
    precondition(decoded == pack && reread == pack)

    func read(_ json: String) throws -> FocusPack {
        try Data(json.utf8).write(to: file)
        return try FocusPack.read(file)
    }

    func reject(_ url: URL) throws {
        do {
            _ = try FocusPack.read(url)
            preconditionFailure("Accepted invalid Focus Blocks input")
        } catch let error as LocalizedError {
            precondition(error.errorDescription?.isEmpty == false)
        }
    }

    let boundary = original + String(repeating: " ", count: 4096 - original.utf8.count)
    let exactSize = try read(boundary)
    precondition(exactSize == pack)
    try Data((boundary + " ").utf8).write(to: file)
    try reject(file)

    let escaped = try read(original.replacingOccurrences(of: #""minutes""#, with: #""min\u0075tes""#))
    precondition(escaped == pack)
    for minutes in [15, 90] {
        let valid = try read(original.replacingOccurrences(of: "45", with: String(minutes)))
        precondition(valid.minutes == minutes && valid.verify())
    }
    for start in [0, 570, 601, 1439] {
        let wrong = try read(original.replacingOccurrences(of: "600", with: String(start)))
        precondition(wrong.expectedStart == start && !wrong.verify())
    }

    let invalidSettings = [
        ("\"format\": 1", "\"format\": 2"), (#""focus-blocks""#, #""other""#),
        (#""0.3""#, #""0.4""#), (#""Daily Planner""#, #""Other""#),
        (#""schedule""#, #""run""#), ("\"version\": 1", "\"version\": 0"),
        ("\"version\": 1", "\"version\": 1000"), ("45", "10"), ("45", "95"),
        ("45", "44"), ("45", "true"), ("600", "-1"), ("600", "1440"),
    ]
    for (before, after) in invalidSettings {
        let data = Data(original.replacingOccurrences(of: before, with: after).utf8)
        precondition((try? JSONDecoder().decode(FocusPack.self, from: data)) == nil)
        try data.write(to: file)
        try reject(file)
    }
    for json in [
        "", "[]", "{}",
        original.replacingOccurrences(of: "45", with: "45.0"),
        original.replacingOccurrences(of: "45", with: "45e0"),
        original.replacingOccurrences(of: "45", with: "045"),
        original.replacingOccurrences(of: "600", with: "600, \"expectedStart\": 600"),
        original.replacingOccurrences(of: "600", with: #"600, "expected\u0053tart": 600"#),
        original.replacingOccurrences(of: "600", with: "600, \"code\": \"print(1)\""),
        original.replacingOccurrences(of: ",\n  \"expectedStart\": 600", with: ""),
        original.replacingOccurrences(of: "600", with: "600,"),
        original + "{}",
    ] {
        try Data(json.utf8).write(to: file)
        try reject(file)
    }
    try Data([0xff]).write(to: file)
    try reject(file)
    try reject(directory)
    let link = directory.appending(path: "link.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    try reject(link)
    let pipe = directory.appending(path: "pipe.json")
    precondition(pipe.withUnsafeFileSystemRepresentation { mkfifo($0!, 0o600) } == 0)
    try reject(pipe)
    print("FocusPack example, roundtrip, file limits, invalid input and sample checks passed")
}
