import Darwin
import Foundation

struct FocusPack: Codable, Equatable {
    let version: Int
    let minutes: Int
    let expectedStart: Int

    private struct Key: CodingKey {
        let stringValue: String
        init(_ name: String) { stringValue = name }
        init(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { return nil }
        var intValue: Int? { nil }
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Key.self)
        guard fields.allKeys.count == 8,
              try fields.decode(Int.self, forKey: Key("format")) == 1,
              try fields.decode(String.self, forKey: Key("id")) == "focus-blocks",
              try fields.decode(String.self, forKey: Key("role")) == "Daily Planner",
              try fields.decode(String.self, forKey: Key("action")) == "schedule"
        else { throw FocusPackError.format }
        guard try fields.decode(String.self, forKey: Key("app")) == "0.3" else {
            throw FocusPackError.incompatible
        }

        version = try fields.decode(Int.self, forKey: Key("version"))
        minutes = try fields.decode(Int.self, forKey: Key("minutes"))
        expectedStart = try fields.decode(Int.self, forKey: Key("expectedStart"))
        guard (1...999).contains(version), (15...90).contains(minutes),
              minutes.isMultiple(of: 5), (0..<1440).contains(expectedStart)
        else { throw FocusPackError.format }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: Key.self)
        try fields.encode(1, forKey: Key("format"))
        try fields.encode("focus-blocks", forKey: Key("id"))
        try fields.encode("0.3", forKey: Key("app"))
        try fields.encode("Daily Planner", forKey: Key("role"))
        try fields.encode("schedule", forKey: Key("action"))
        try fields.encode(version, forKey: Key("version"))
        try fields.encode(minutes, forKey: Key("minutes"))
        try fields.encode(expectedStart, forKey: Key("expectedStart"))
    }

    static func read(_ url: URL) throws -> FocusPack {
        try decode(readData(url, limit: 4096))
    }

    static func readData(_ url: URL, limit: Int) throws -> Data {
        guard url.isFileURL else { throw FocusPackError.file }
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            var info = stat()
            guard let path, lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return -1 }
            return open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC | O_NOCTTY)
        }
        guard fd >= 0 else { throw FocusPackError.file }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw FocusPackError.file }
        guard info.st_size <= limit else { throw FocusPackError.size }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data: Data
        do { data = try handle.read(upToCount: limit) ?? Data() }
        catch { throw FocusPackError.file }
        guard fstat(fd, &info) == 0 else { throw FocusPackError.file }
        guard info.st_size <= limit else { throw FocusPackError.size }
        guard data.count == info.st_size else { throw FocusPackError.file }
        return data
    }

    static func decode(_ data: Data) throws -> FocusPack {
        guard data.count <= 4096 else { throw FocusPackError.size }
        guard let pack = try decodeJSON(data) else { throw FocusPackError.format }
        return pack
    }

    private static func decodeJSON(_ data: Data) throws -> FocusPack? {
        // JSONDecoder collapses duplicate keys and accepts integer-valued decimals.
        let string = #""(?:[^"\\\x00-\x1F]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*""#
        let ws = #"[ \t\r\n]*"#
        guard let json = String(data: data, encoding: .utf8),
              let member = try? Regex("\(ws)(\(string))\(ws):\(ws)(?:\(string)|-?(?:0|[1-9][0-9]*))\(ws)([,}])",
                                      as: (Substring, Substring, Substring).self)
                .matchingSemantics(.unicodeScalar),
              let opening = json.prefixMatch(of: #/[ \t\r\n]*\{/#.matchingSemantics(.unicodeScalar))
        else { return nil }

        let decoder = JSONDecoder()
        var remaining = json[opening.range.upperBound...]
        var keys: Set<String> = []
        while let field = remaining.prefixMatch(of: member) {
            guard let key = try? decoder.decode(String.self, from: Data(field.1.utf8)),
                  keys.insert(key).inserted else { return nil }
            remaining = remaining[field.range.upperBound...]
            if field.2 == "}" {
                guard remaining.utf8.allSatisfy({ [9, 10, 13, 32].contains($0) }) else { return nil }
                do { return try decoder.decode(FocusPack.self, from: data) }
                catch is DecodingError { return nil }
            }
        }
        return nil
    }

    func verify() -> Bool {
        var schedule = Sample.schedule
        schedule.duration = minutes
        schedule.busy.append(570..<600)
        return suggestedStart(in: schedule) == expectedStart
    }
}

private enum FocusPackError: LocalizedError {
    case file, size, format, incompatible

    var errorDescription: String? {
        switch self {
        case .file: return "Choose a readable local file."
        case .size: return "The selected file exceeds the size limit for this import."
        case .format: return "This file isn’t a supported Focus Blocks pack. Choose the original JSON file."
        case .incompatible: return "This pack needs another app version. Choose a pack for AxisZero OS 0.3."
        }
    }
}
