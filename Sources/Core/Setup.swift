import Foundation

extension Names {
    static let limit = 48

    /// Names as they are applied: trimmed, with the default standing in for a blank field.
    var resolved: Names {
        func pick(_ value: String, _ fallback: String) -> String {
            let trimmed = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.limit))
            return trimmed.isEmpty ? fallback : trimmed
        }
        return Names(workspace: pick(workspace, Names().workspace), assistant: pick(assistant, Names().assistant))
    }
}

// The draft is what was typed; `names` changes only on save, so leaving never applies anything.
extension Workspace {
    var hasChanges: Bool { draft != nil && draft != names }

    mutating func editDraft(_ next: Names) {
        draft = Names(workspace: String(next.workspace.prefix(Names.limit)),
                      assistant: String(next.assistant.prefix(Names.limit)))
    }

    mutating func saveSetup() {
        names = (draft ?? names).resolved
        draft = nil
        setupComplete = true
    }

    /// Skip and Cancel keep only changed names for later.
    mutating func leaveSetup() {
        if !hasChanges { draft = nil }
        setupComplete = true
    }
}
