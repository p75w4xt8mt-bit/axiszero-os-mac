import SwiftUI

/// Selection lives only in this review. Closing the sheet discards it.
struct BrainContext: View {
    let store: Store
    let role: Specialist
    let input: String
    let send: (BrainSelection) -> Void
    @Environment(\.dismiss) private var dismiss
    @LocalState private var notes: [BrainNote] = []
    @LocalState private var selection = Set<UUID>()
    @LocalState private var problem: String?
    private var selected: [BrainNote] { notes.filter { selection.contains($0.id) } }
    private var preview: String { BrainNote.request(input, including: selected) }

    var body: some View {
        EditorSheet(heading: "Share with \(role.title)", problem: problem, failed: false) {
            Text("For this request only. Review the text going to \(store.connections.mode.recipient). Usage charges may apply.")
            if notes.isEmpty { Text("No notes available. Create notes in Brain first.") }
            ForEach(notes) { note in
                Toggle(isOn: Binding(get: { selection.contains(note.id) }, set: {
                    if $0 { selection.insert(note.id) } else { selection.remove(note.id) }
                })) {
                    Text(verbatim: note.title)
                    Text(note.date.formatted()).foregroundStyle(Color.mist)
                }
            }
            Divider()
            Text("Request and selected notes").font(.headline)
            Text(verbatim: preview).textSelection(.enabled)
            if preview.utf8.count > SpecialistDraft.inputLimit {
                Text("Select less text. Limit \(SpecialistDraft.inputLimit) bytes.").foregroundStyle(.orange)
            }
        } actions: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            Button("Send once") {
                do {
                    let reviewed = BrainSelection(brain: store.brain, notes: selected, input: input)
                    _ = try reviewed.resolve()
                    dismiss()
                    send(reviewed)
                } catch {
                    selection = []
                    notes = []
                    problem = "Notes changed or became unavailable. Close and review again. Nothing sent."
                }
            }.disabled(selection.isEmpty || preview.utf8.count > SpecialistDraft.inputLimit)
        }
        .onAppear {
            do { notes = try store.brain.notes() } catch { problem = error.localizedDescription }
        }
    }
}
