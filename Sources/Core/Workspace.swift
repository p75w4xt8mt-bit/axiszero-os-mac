import Foundation

struct Names: Codable, Equatable {
    var workspace = "My workspace"
    var assistant = "Nova"
}

struct Workspace: Codable, Equatable {
    var version = 1
    var names = Names()
    var setupComplete = false
    var draft: Names?
    var plannerVersion: Int?
    var plannerPaused: Bool?
    var focusPack: FocusPack? {
        didSet { version = requiredVersion }
    }
    var personal: PersonalDay? {
        didSet { version = requiredVersion }
    }
    var specialistHires: [SpecialistHire]? {
        didSet { version = requiredVersion }
    }

    var routinePrompts: [RoutinePrompt]? {
        didSet { version = requiredVersion }
    }

    var sales: SalesState? {
        didSet { version = requiredVersion }
    }

    private var requiredVersion: Int {
        if personal?.tasks.contains(where: { $0.owner != nil || $0.brainNoteID != nil }) == true { return 8 }
        if sales != nil || personal?.tasks.contains(where: { $0.salesLeadID != nil }) == true { return 7 }
        if routinePrompts != nil { return 6 }
        if specialistHires != nil { return 5 }
        if let personal { return personal.tasks.contains { $0.dueMinute != nil } ? 4 : 3 }
        return focusPack == nil ? 1 : 2
    }

    var showingTasks: Bool { personal?.showingTasks == true }

    var sampleSchedule: Schedule {
        var schedule = Sample.schedule
        if let focusPack { schedule.duration = focusPack.minutes }
        return schedule
    }

    func validate() throws {
        // Older apps must fail closed instead of dropping an installed pack on their next save.
        guard version == requiredVersion,
              focusPack == nil || (plannerVersion == 1 && focusPack?.verify() == true),
              plannerPaused == nil || plannerVersion == 1, plannerVersion == nil || plannerVersion == 1,
              [names.workspace, names.assistant].allSatisfy({
                  !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= Names.limit
              }), (draft?.workspace.count ?? 0) <= Names.limit, (draft?.assistant.count ?? 0) <= Names.limit
        else { throw CocoaError(.fileReadCorruptFile) }
        if let specialistHires {
            guard !specialistHires.isEmpty,
                  Set(specialistHires.map(\.role)).count == specialistHires.count,
                  specialistHires.allSatisfy({ $0.role != .planner && $0.version == 1 })
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        if let routinePrompts {
            guard !routinePrompts.isEmpty,
                  Set(routinePrompts.map(\.id)).count == routinePrompts.count,
                  Set(routinePrompts.map(\.target)).count == routinePrompts.count,
                  routinePrompts.allSatisfy(\.isValid)
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        try personal?.validate()
        try sales?.validate()
    }
}

struct WorkspaceFile {
    let url: URL

    func load() throws -> Workspace {
        try BrainStore(workspaceFile: self).storage { try loadStored() }
    }

    func loadStored() throws -> Workspace {
        guard try BrainDisk.exists(url, as: .typeRegular) else { return Workspace() }
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return Workspace() }
        return try Self.decode(data)
    }

    static func decode(_ data: Data) throws -> Workspace {
        let workspace = try JSONDecoder().decode(Workspace.self, from: data)
        try workspace.validate()
        return workspace
    }

    func save(_ workspace: Workspace, replacing previous: Workspace) throws {
        try BrainStore(workspaceFile: self).storage {
            guard try loadStored() == previous else { throw CocoaError(.fileWriteFileExists) }
            try writeStored(workspace)
        }
    }

    func writeStored(_ workspace: Workspace) throws {
        try workspace.validate()
        try BrainDisk.createDirectory(url.deletingLastPathComponent())
        try JSONEncoder().encode(workspace).write(to: url, options: .atomic)
    }
}
