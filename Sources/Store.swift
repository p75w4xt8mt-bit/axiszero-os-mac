import SwiftUI

@MainActor @Observable
final class Store {
    let connections = Connections()
    let alerts = RoutineAlerts()
    private let file = WorkspaceFile(url: URL.applicationSupportDirectory.appending(path: "AxisZero OS/workspace.json"))
    var brain: BrainStore { BrainStore(workspaceFile: file) }
    var restoreID = UUID()
    private(set) var workspace = Workspace()
    var loadFailed = false
    var saveFailed = false
    var settingUp = false
    var routine: DailyRoutine?
    var editingRoutine = false
    var routineRequest: String?
    var requestedRole: Specialist?
    var localCommand: LocalCommand?
    var busy: [Range<Int>] = []

    init() { reload() }

    #if !FIRST_USE
    func quickCapture() {
        let voice = connections.voice
        let blocked = loadFailed || saveFailed || settingUp || connections.presented ||
            routine != nil || editingRoutine || requestedRole != nil || voice.requestingPermission || voice.guidingPack
        if let command = LocalCommand.quickCapture(in: workspace, current: localCommand, voice: voice.phase, blocked: blocked) {
            localCommand = command
        }
    }
    #endif

    func reload() {
        do {
            workspace = try file.load()
            settingUp = !workspace.setupComplete
            loadFailed = false
            alerts.sync(workspace)
        } catch {
            loadFailed = true
            // An unreadable workspace has no reminders to announce.
            alerts.sync(Workspace())
        }
    }

    @discardableResult
    func save(_ next: Workspace) -> Bool {
        guard !loadFailed else { return false }
        do {
            try file.save(next, replacing: workspace)
            let changedReminders = next.routinePrompts != workspace.routinePrompts || next.setupComplete != workspace.setupComplete
            workspace = next
            saveFailed = false
            if changedReminders { alerts.sync(workspace) }
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    func savePersonal(_ day: PersonalDay) -> Bool {
        var next = workspace
        next.personal = day
        return save(next)
    }

    func notify(_ on: Bool) {
        Task {
            await alerts.setEnabled(on)
            alerts.sync(workspace)
        }
    }

    func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func restore(_ backup: BrainSnapshot, replacing previous: BrainSnapshot) throws {
        guard previous.workspace == workspace else { throw BrainError.stale }
        try brain.restore(backup, replacing: previous)
        reloadAfterRestore()
    }

    func reloadAfterRestore() {
        connections.voice.disable()
        connections.select(.sample)
        localCommand = nil
        routine = nil
        routineRequest = nil
        editingRoutine = false
        requestedRole = nil
        busy = []
        saveFailed = false
        reload()
        restoreID = UUID()
    }
}

// Use the property wrapper on Command Line Tools without the SwiftUI State macro plugin.
typealias LocalState<Value> = State<Value>
