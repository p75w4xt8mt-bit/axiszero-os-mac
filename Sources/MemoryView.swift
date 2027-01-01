import SwiftUI

struct MemoryView: View {
    let commit: (AssistantMemory) -> Bool

    @Environment(\.dismiss) private var dismiss
    @LocalState private var draft: AssistantMemory
    @LocalState private var confirmingClear = false
    @LocalState private var failed = false

    init(memory: AssistantMemory, commit: @escaping (AssistantMemory) -> Bool) {
        self.commit = commit
        _draft = LocalState(initialValue: memory)
    }

    private var problem: String? {
        if draft.start >= draft.end { return "Working hours must start before they end." }
        if draft.priorities.count > 240 { return "Keep priorities to 240 characters." }
        if draft.notes.count > 2000 { return "Keep project notes to 2000 characters." }
        return nil
    }

    var body: some View {
        EditorSheet(heading: "What you remember", problem: problem, failed: failed) {
            Text("When do you work best? Set your hours and focus time. Add a priority and a current project if you like. Save keeps these preferences on this Mac.")
                .font(.callout).foregroundStyle(Color.mist)
            HStack {
                timeField("Work starts", $draft.start)
                Spacer()
                timeField("Work ends", $draft.end)
            }
            Picker("Focus", selection: $draft.focus) {
                ForEach(AssistantMemory.Focus.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            header("Priorities", $draft.priorities, limit: 240)
            TextField("Priorities", text: $draft.priorities, axis: .vertical)
                .labelsHidden().lineLimit(2...4)
            header("Project notes", $draft.notes, limit: 2000)
            TextEditor(text: $draft.notes)
                .font(.body).frame(height: 74).accessibilityLabel("Project notes")
                .scrollContentBackground(.hidden).padding(5)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 6))
        } actions: {
            Button("Clear all…", role: .destructive) { confirmingClear = true }
                .confirmationDialog("Clear all preferences?", isPresented: $confirmingClear, titleVisibility: .visible) {
                    Button("Clear all preferences", role: .destructive) { finish(AssistantMemory()) }
                } message: {
                    Text("Working hours and focus return to defaults. Priorities and project notes are erased. Tasks and separate Brain notes stay.")
                }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            // Command-Return, so plain Return stays available for new lines in notes.
            Button("Save") { finish(draft) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(problem != nil)
        }
    }

    private func finish(_ memory: AssistantMemory) {
        if commit(memory) { dismiss() } else { failed = true }
    }

    private func header(_ label: String, _ text: Binding<String>, limit: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("\(text.wrappedValue.count)/\(limit)").font(.caption).foregroundStyle(Color.mist)
            Button("Clear") { text.wrappedValue = "" }
                .disabled(text.wrappedValue.isEmpty).accessibilityLabel("Clear \(label.lowercased())")
        }
    }
}

/// Store the clock reading independently of daylight saving changes.
func timeField(_ label: String, _ minutes: Binding<Int>) -> some View {
    DatePicker(label, selection: Binding(
        get: { Date(timeIntervalSinceReferenceDate: Double(minutes.wrappedValue * 60)) },
        set: { minutes.wrappedValue = (Int($0.timeIntervalSinceReferenceDate / 60) % 1440 + 1440) % 1440 }
    ), displayedComponents: .hourAndMinute)
    .environment(\.timeZone, .gmt)
}
