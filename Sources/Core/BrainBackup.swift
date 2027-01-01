import Darwin
import Foundation

struct BrainSnapshot: Equatable {
    let workspace: Workspace
    let notes: [BrainNote]
    fileprivate let hasWorkspaceFile: Bool

    var summary: String {
        func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
        return [workspace.names.workspace, count(workspace.personal?.tasks.count ?? 0, "task"),
                count(notes.count, "note"), count(workspace.sales?.leads.count ?? 0, "sales record")]
            .joined(separator: " · ")
    }

    fileprivate init(workspace: Workspace, notes: [BrainNote], hasWorkspaceFile: Bool) {
        self.workspace = workspace
        self.notes = notes.sorted { ($0.date, $0.filename) > ($1.date, $1.filename) }
        self.hasWorkspaceFile = hasWorkspaceFile
    }
}

private struct BrainArchive: Codable {
    static let byteLimit = 64 * 1024 * 1024
    let version: Int
    let workspace: Workspace
    let hasWorkspaceFile: Bool
    let notes: [String]
    let originalWorkspace: Data?

    init(_ snapshot: BrainSnapshot) {
        version = 1
        workspace = snapshot.workspace
        hasWorkspaceFile = snapshot.hasWorkspaceFile
        originalWorkspace = nil
        notes = snapshot.notes.map { String(decoding: $0.markdown, as: UTF8.self) }
    }

    func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.byteLimit else { throw BrainError.tooLarge }
        return data
    }

    static func decode(_ data: Data, journal: Bool = false) throws -> (snapshot: BrainSnapshot, original: Data?) {
        do {
            guard try JSONDecoder().decode(BrainArchiveVersion.self, from: data).version == 1 else {
                throw BrainError.unsupportedBackup
            }
            let archive = try JSONDecoder().decode(Self.self, from: data)
            guard (1...8).contains(archive.workspace.version) else { throw BrainError.unsupportedBackup }
            try archive.workspace.validate()
            let notes = try archive.notes.map { try BrainNote(markdown: Data($0.utf8)) }
            guard Set(notes.map(\.id)).count == notes.count,
                  archive.hasWorkspaceFile || archive.workspace == Workspace()
            else { throw BrainError.invalidBackup }
            if let original = archive.originalWorkspace {
                guard journal, archive.hasWorkspaceFile, try WorkspaceFile.decode(original) == archive.workspace
                else { throw BrainError.invalidBackup }
            }
            return (BrainSnapshot(workspace: archive.workspace, notes: notes, hasWorkspaceFile: archive.hasWorkspaceFile),
                    archive.originalWorkspace)
        } catch let error as BrainError {
            throw error
        } catch {
            throw BrainError.invalidBackup
        }
    }
}

private struct BrainArchiveVersion: Decodable {
    let version: Int
}

// A lossless copy of the managed files, including unreadable contents and missing files.
fileprivate struct BrainFiles: Codable, Equatable {
    var workspace: Data?
    var notes: [String: Data]

    func snapshot() throws -> BrainSnapshot {
        try BrainSnapshot(workspace: workspace.map(WorkspaceFile.decode) ?? Workspace(),
                          notes: notes.map { try Self.note(filename: $0.key, bytes: $0.value) },
                          hasWorkspaceFile: workspace != nil)
    }

    static func note(filename: String, bytes: Data) throws -> BrainNote {
        let note = try BrainNote(markdown: bytes)
        guard note.filename == filename else { throw BrainError.invalidNote }
        return note
    }

    static func validatePaths(_ names: [String]) throws {
        guard names.allSatisfy({ name in
            !name.contains("/") && !name.contains("\\") && name.rangeOfCharacter(from: .controlCharacters) == nil &&
                (name as NSString).pathExtension.lowercased() == "md"
        }), Set(names.map { $0.folding(options: .caseInsensitive, locale: nil) }).count == names.count
        else { throw BrainError.unsafePath }
    }
}

private struct BrainJournal: Codable {
    static let byteLimit = 2 * BrainArchive.byteLimit
    var version = 2
    let files: BrainFiles

    static func decode(_ data: Data) throws -> BrainFiles {
        if try JSONDecoder().decode(BrainArchiveVersion.self, from: data).version == 2 {
            let journal = try JSONDecoder().decode(Self.self, from: data)
            try BrainFiles.validatePaths(Array(journal.files.notes.keys))
            return journal.files
        }

        // An older build may have left a version 1 restore journal.
        let legacy = try BrainArchive.decode(data, journal: true)
        let workspace = try legacy.original ?? (legacy.snapshot.hasWorkspaceFile ? JSONEncoder().encode(legacy.snapshot.workspace) : nil)
        return BrainFiles(workspace: workspace, notes: Dictionary(uniqueKeysWithValues:
            legacy.snapshot.notes.map { ($0.filename, $0.markdown) }))
    }
}

struct BrainRepairPreview {
    let backup: BrainSnapshot
    fileprivate let original: BrainFiles

    var workspaceUnreadable: Bool {
        guard let bytes = original.workspace else { return false }
        return (try? WorkspaceFile.decode(bytes)) == nil
    }

    var unreadableNoteCount: Int {
        original.notes.count { (try? BrainFiles.note(filename: $0.key, bytes: $0.value)) == nil }
    }

    var currentNoteCount: Int { original.notes.count }
}

extension BrainStore {
    private var pendingURL: URL {
        workspaceFile.url.deletingLastPathComponent().appending(path: ".axiszero-restore-pending.json")
    }
    var recoveryCopyURL: URL {
        workspaceFile.url.deletingLastPathComponent().appending(path: ".axiszero-restore-recovery.json")
    }

    func snapshot() throws -> BrainSnapshot {
        try storage { try storedFiles().snapshot() }
    }

    func backup(to url: URL) throws {
        try storage {
            try checkExportDestination(url)
            try BrainDisk.createFile(BrainArchive(storedFiles().snapshot()).encode(), at: url)
        }
    }

    func previewRestore(from url: URL) throws -> BrainSnapshot {
        guard let data = try BrainDisk.read(url, limit: BrainJournal.byteLimit) else { throw BrainError.invalidBackup }
        guard let format = try? JSONDecoder().decode(BrainArchiveVersion.self, from: data) else {
            throw BrainError.invalidBackup
        }
        if format.version == 2 { return try BrainJournal.decode(data).snapshot() }
        guard data.count <= BrainArchive.byteLimit else { throw BrainError.tooLarge }
        return try BrainArchive.decode(data).snapshot
    }

    func restore(_ preview: BrainSnapshot, replacing previous: BrainSnapshot) throws {
        try storage {
            let current = try storedFiles()
            guard try current.snapshot() == previous else { throw BrainError.stale }
            guard preview != previous else { return }
            try replace(files(for: preview, preserving: current), previous: current, recovery: recoveryCopyURL)
        }
    }

    func previewRepair(from url: URL) throws -> BrainRepairPreview {
        let backup = try previewRestore(from: url)
        return try storage {
            let preview = try BrainRepairPreview(backup: backup, original: storedFiles())
            guard preview.workspaceUnreadable || preview.unreadableNoteCount > 0 else { throw BrainError.repairNotNeeded }
            return preview
        }
    }

    /// Rechecks the reviewed bytes and returns the preserved raw files as a JSON copy.
    @discardableResult
    func repair(_ preview: BrainRepairPreview) throws -> URL {
        try storage {
            let current = try storedFiles()
            guard current == preview.original else { throw BrainError.stale }
            let copy = workspaceFile.url.deletingLastPathComponent()
                .appending(path: "AxisZero repair copy " + UUID().uuidString + ".json")
            guard try !BrainDisk.exists(copy, as: .typeRegular) else { throw CocoaError(.fileWriteFileExists) }
            try replace(files(for: preview.backup, preserving: current), previous: current, recovery: copy)
            return copy
        }
    }

    func clear(replacing previous: [BrainNote]) throws {
        try storage {
            let current = try storedFiles()
            guard try current.snapshot().notes == previous.sorted(by: { ($0.date, $0.filename) > ($1.date, $1.filename) })
            else { throw BrainError.stale }
            guard !previous.isEmpty else { return }
            try replace(BrainFiles(workspace: current.workspace, notes: [:]), previous: current, recovery: nil)
        }
    }

    // The journal remains until rollback finishes. A successful restore renames it into the recovery copy.
    func recover() throws {
        guard let data = try BrainDisk.read(pendingURL, limit: BrainJournal.byteLimit) else { return }
        let previous = try BrainJournal.decode(data)
        try apply(previous)
        try FileManager.default.removeItem(at: pendingURL)
    }

    func checkExportDestination(_ url: URL) throws {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        let brain = directory.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        let reserved = [workspaceFile.url, pendingURL, recoveryCopyURL].map {
            $0.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
        }
        guard path != brain, !path.hasPrefix(brain + "/"), !reserved.contains(path)
        else { throw BrainError.unsafePath }
    }

    private func storedFiles() throws -> BrainFiles {
        let workspace = try BrainDisk.read(workspaceFile.url, limit: BrainArchive.byteLimit)
        var files = BrainFiles(workspace: workspace, notes: [:])
        var remaining = BrainArchive.byteLimit - (workspace?.count ?? 0)
        for url in try managedNotes() {
            guard let bytes = try BrainDisk.read(url, limit: remaining) else { throw BrainError.stale }
            remaining -= bytes.count
            files.notes[url.lastPathComponent] = bytes
        }
        return files
    }

    private func managedNotes() throws -> [URL] {
        guard try BrainDisk.exists(directory, as: .typeDirectory) else { return [] }
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "md" }
        try BrainFiles.validatePaths(urls.map(\.lastPathComponent))
        for url in urls {
            guard try BrainDisk.exists(url, as: .typeRegular) else { throw BrainError.stale }
        }
        return urls
    }

    private func files(for snapshot: BrainSnapshot, preserving current: BrainFiles) throws -> BrainFiles {
        var workspace: Data?
        if snapshot.hasWorkspaceFile {
            if let bytes = current.workspace, (try? WorkspaceFile.decode(bytes)) == snapshot.workspace {
                workspace = bytes
            } else {
                workspace = try JSONEncoder().encode(snapshot.workspace)
            }
        }
        return BrainFiles(workspace: workspace, notes: Dictionary(uniqueKeysWithValues:
            snapshot.notes.map { ($0.filename, $0.markdown) }))
    }

    private func replace(_ next: BrainFiles, previous: BrainFiles, recovery: URL?) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let journal = try encoder.encode(BrainJournal(files: previous))
        guard journal.count <= BrainJournal.byteLimit else { throw BrainError.tooLarge }
        if let recovery { _ = try BrainDisk.exists(recovery, as: .typeRegular) }
        try BrainDisk.createDirectory(workspaceFile.url.deletingLastPathComponent())
        try journal.write(to: pendingURL, options: .atomic)
        do {
            try apply(next, replacing: previous)
            if let recovery {
                // One same-directory rename both commits the restore and replaces the old recovery copy.
                _ = try BrainDisk.exists(recovery, as: .typeRegular)
                guard rename(pendingURL.path, recovery.path) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
            } else {
                try FileManager.default.removeItem(at: pendingURL)
            }
        } catch {
            let restoreError = error
            try recover()
            throw restoreError
        }
    }

    private func apply(_ next: BrainFiles, replacing current: BrainFiles? = nil) throws {
        let names = Set(try managedNotes().map(\.lastPathComponent))
        let hasWorkspace = try BrainDisk.exists(workspaceFile.url, as: .typeRegular)
        if !next.notes.isEmpty { try BrainDisk.createDirectory(directory) }
        // Remove obsolete names first so a differently cased name can be restored on APFS.
        for name in names where next.notes[name] == nil {
            try FileManager.default.removeItem(at: directory.appending(path: name))
        }
        for (name, bytes) in next.notes where current?.notes[name] != bytes {
            let url = directory.appending(path: name)
            if !names.contains(name) {
                try BrainDisk.createFile(bytes, at: url)
            } else {
                try bytes.write(to: url, options: .atomic)
            }
        }
        if let bytes = next.workspace {
            if bytes != current?.workspace { try bytes.write(to: workspaceFile.url, options: .atomic) }
        } else if hasWorkspace {
            try FileManager.default.removeItem(at: workspaceFile.url)
        }
    }
}
