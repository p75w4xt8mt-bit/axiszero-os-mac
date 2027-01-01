import Foundation

enum BrainCategory: String, CaseIterable, Codable, Identifiable {
    case about, preferences, projects, people, knowledge, decisions, daily

    var id: String { rawValue }
}

enum BrainError: LocalizedError {
    case invalidNote, invalidBackup, unsupportedBackup, tooLarge, unsafePath, stale, repairNotNeeded

    var errorDescription: String? {
        switch self {
        case .invalidNote: "Use a nonempty title and body in valid UTF-8 Markdown."
        case .invalidBackup: "The backup has invalid workspace or note data."
        case .unsupportedBackup: "This backup format is unsupported."
        case .tooLarge: "The file exceeds the size limit."
        case .unsafePath: "Use a regular file in a folder without symbolic links."
        case .repairNotNeeded: "The workspace and notes are readable. Use Restore instead."
        case .stale: "The saved content changed. Reload it and review your changes again."
        }
    }
}

struct BrainNote: Equatable, Identifiable {
    let id: UUID
    let title: String
    let body: String
    let category: BrainCategory
    let date: Date
    let markdown: Data

    private struct Header: Codable {
        let id: UUID
        let title: String
        let category: BrainCategory
        let date: Date
    }

    static let byteLimit = 256 * 1024
    private static let fence = "---\n"
    private static let separator = "\n---\n"

    init(id: UUID, title: String, body: String, category: BrainCategory, date: Date) throws {
        let header = try JSONEncoder().encode(Header(id: id, title: title, category: category, date: date))
        try self.init(markdown: Data((Self.fence + String(decoding: header, as: UTF8.self) + Self.separator + body).utf8))
    }

    init(markdown: Data) throws {
        let text = try Self.text(markdown)
        guard text.hasPrefix(Self.fence),
              let separator = text.dropFirst(Self.fence.count).range(of: Self.separator),
              let header = try? JSONDecoder().decode(Header.self, from: Data(text.dropFirst(Self.fence.count)[..<separator.lowerBound].utf8))
        else { throw BrainError.invalidNote }
        let body = String(text[separator.upperBound...])
        guard Self.validTitle(header.title), !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              header.date.timeIntervalSinceReferenceDate.isFinite
        else { throw BrainError.invalidNote }
        self.id = header.id
        self.title = header.title
        self.body = body
        self.category = header.category
        self.date = header.date
        self.markdown = markdown
    }

    static func text(_ data: Data) throws -> String {
        guard data.count <= byteLimit else { throw BrainError.tooLarge }
        guard let text = String(data: data, encoding: .utf8), !text.contains("\0") else { throw BrainError.invalidNote }
        return text
    }

    static func validTitle(_ title: String) -> Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 200 &&
            title.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    var filename: String { id.uuidString.lowercased() + ".md" }
}

struct BrainImport {
    let title: String
    let body: String
    let category: BrainCategory?
    let date: Date?
}

struct BrainStore {
    let workspaceFile: WorkspaceFile

    // ponytail: serialize storage in this app process. Add an interprocess lock if multiple writers are supported.
    static let storageLock = NSRecursiveLock()
    var directory: URL { workspaceFile.url.deletingLastPathComponent().appending(path: "Brain") }

    func notes() throws -> [BrainNote] {
        try storage { try storedNotes() }
    }

    func search(_ query: String, category: BrainCategory? = nil) throws -> [BrainNote] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        return try notes().filter { note in
            (category == nil || note.category == category) && terms.allSatisfy {
                note.title.localizedStandardContains($0) || note.body.localizedStandardContains($0)
            }
        }
    }

    @discardableResult
    func add(title: String, body: String, category: BrainCategory, date: Date = Date()) throws -> BrainNote {
        try storage {
            let note = try BrainNote(id: UUID(), title: title, body: body, category: category, date: date)
            try BrainDisk.createDirectory(directory)
            try BrainDisk.createFile(note.markdown, at: directory.appending(path: note.filename))
            return note
        }
    }

    @discardableResult
    func update(_ previous: BrainNote, title: String, body: String, category: BrainCategory) throws -> BrainNote {
        try storage {
            let url = try checkedURL(previous)
            let note = try BrainNote(id: previous.id, title: title, body: body, category: category, date: previous.date)
            try note.markdown.write(to: url, options: .atomic)
            return note
        }
    }

    func delete(_ previous: BrainNote) throws {
        try storage { try FileManager.default.removeItem(at: checkedURL(previous)) }
    }

    func previewImport(from url: URL) throws -> BrainImport {
        guard url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "markdown",
              let data = try BrainDisk.read(url, limit: BrainNote.byteLimit)
        else { throw BrainError.invalidNote }
        if let note = try? BrainNote(markdown: data) {
            return BrainImport(title: note.title, body: note.body, category: note.category, date: note.date)
        }
        let text = try BrainNote.text(data)
        let lines = text.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let first = lines.first ?? ""
        let heading = first.hasPrefix("# ") ? String(first.dropFirst(2)) : nil
        let title = heading ?? url.deletingPathExtension().lastPathComponent
        let body = heading == nil ? text : String(lines.last ?? "")
        guard BrainNote.validTitle(title), !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              heading == nil || lines.count == 2
        else { throw BrainError.invalidNote }
        _ = try BrainNote(id: UUID(), title: title, body: body, category: .knowledge, date: Date())
        return BrainImport(title: title, body: body, category: nil, date: nil)
    }

    @discardableResult
    func importNote(_ preview: BrainImport, category: BrainCategory? = nil) throws -> BrainNote {
        try add(title: preview.title, body: preview.body, category: category ?? preview.category ?? .knowledge,
                date: preview.date ?? Date())
    }

    func export(_ note: BrainNote, to url: URL) throws {
        try storage {
            _ = try checkedURL(note)
            guard ["md", "markdown"].contains(url.pathExtension.lowercased()) else { throw BrainError.invalidNote }
            try checkExportDestination(url)
            try BrainDisk.createFile(note.markdown, at: url)
        }
    }

    func storage<Value>(_ work: () throws -> Value) throws -> Value {
        try Self.storageLock.withLock {
            try recover()
            return try work()
        }
    }

    func storedNotes() throws -> [BrainNote] {
        guard try BrainDisk.exists(directory, as: .typeDirectory) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return try files.filter { $0.pathExtension.lowercased() == "md" }.map { url in
            guard let data = try BrainDisk.read(url, limit: BrainNote.byteLimit) else { throw BrainError.stale }
            let note = try BrainNote(markdown: data)
            guard note.filename == url.lastPathComponent else { throw BrainError.invalidNote }
            return note
        }.sorted { ($0.date, $0.filename) > ($1.date, $1.filename) }
    }

    private func checkedURL(_ previous: BrainNote) throws -> URL {
        let url = directory.appending(path: previous.filename)
        guard try BrainDisk.read(url, limit: BrainNote.byteLimit) == previous.markdown else { throw BrainError.stale }
        return url
    }
}

enum BrainDisk {
    static func exists(_ url: URL, as type: FileAttributeType) throws -> Bool {
        guard url.isFileURL else { throw BrainError.unsafePath }
        let path = url.path
        guard !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
        else { throw BrainError.unsafePath }
        // macOS exposes these system directories through root-level aliases.
        let aliases = ["/var", "/tmp", "/etc"]
        let checkedPath = aliases.contains { path == $0 || path.hasPrefix($0 + "/") } ? "/private" + path : path
        let checkedURL = URL(fileURLWithPath: checkedPath)
        if checkedPath != "/" {
            let parent = checkedURL.deletingLastPathComponent()
            guard try exists(parent, as: .typeDirectory) else { return false }
        }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: checkedPath)
            guard attributes[.type] as? FileAttributeType == type,
                  type != .typeRegular || (attributes[.referenceCount] as? Int) == 1
            else { throw BrainError.unsafePath }
            return true
        } catch CocoaError.fileReadNoSuchFile {
            return false
        } catch CocoaError.fileNoSuchFile {
            return false
        }
    }

    static func read(_ url: URL, limit: Int) throws -> Data? {
        guard try exists(url, as: .typeRegular) else { return nil }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw BrainError.tooLarge }
        return data
    }

    static func createDirectory(_ url: URL) throws {
        if try !exists(url, as: .typeDirectory) {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    static func createFile(_ data: Data, at url: URL) throws {
        guard try !exists(url, as: .typeRegular) else { throw CocoaError(.fileWriteFileExists) }
        // A sandbox save panel grants the selected file, not its parent folder.
        let staging = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                  appropriateFor: url, create: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let file = staging.appending(path: "content")
        try data.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try FileManager.default.moveItem(at: file, to: url)
    }
}
