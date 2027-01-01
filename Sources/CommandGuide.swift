import SwiftUI

struct CommandGuide: View {
    let store: Store
    let fill: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @LocalState private var query = ""
    @LocalState private var preferences = false

    private let examples = [
        "Add a task to review the quote Friday at 2 PM",
        "Brain dump", "Remember that I prefer mornings", "Find notes about the quote",
        "What do you remember?", "Forget a note", "Brief me on my day", "Review my day",
        "Remind me to review my day every Friday at 4 PM", "Install a pack"
    ] + Specialist.allCases.map { "Hire my \($0.title)" }

    var body: some View {
        EditorSheet(heading: "What can I do?", problem: nil, failed: false) {
            Text("Plan your first day").font(.headline)
            Text("1. Choose your working hours and best focus time. You can skip this and return anytime.")
            Button("Set up Brain…") { preferences = true }
            Text("2. Choose a task example, then Ask. Set Planned day to today to include it in today’s briefing.")
            Text("3. For a focus suggestion, hire Daily Planner in Specialists. Open Morning briefing in My tasks.")
            Divider()
            Text("Try a command").font(.headline)
            Text("Choose an example to fill the request field. Nothing is submitted. These commands open local previews. Custom AI work costs depend on your model.")
            Text(store.connections.mode == .sample ? "On this Mac · No model connected" : "AI requests use \(store.connections.mode.recipient).")
            if !store.workspace.showingTasks {
                Text("Choose My tasks for daily briefings, reviews and reminders.").foregroundStyle(Color.sky)
            }
            #if FIRST_USE
            Text("First use · Voice, model connections and calendars are off for this test.")
                .foregroundStyle(Color.mist)
            #else
            Text("Calendar access is optional. Voice needs microphone permission. Mac speech works where available. Enhanced voice sends audio and spoken text to ElevenLabs and uses credits.")
                .foregroundStyle(Color.mist)
            #endif
            TextField("Search commands", text: $query)
            let matches = examples.filter { query.isEmpty || $0.localizedStandardContains(query) }
            if matches.isEmpty { Text("No matches. Try task, hire or notes.") }
            ForEach(matches, id: \.self) { phrase in
                Button(phrase) {
                    fill(phrase)
                    dismiss()
                }.buttonStyle(.link)
            }
        } actions: {
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .sheet(isPresented: $preferences) {
            MemoryView(memory: store.workspace.personal?.memory ?? AssistantMemory()) { memory in
                var day = store.workspace.personal ?? PersonalDay()
                day.memory = memory
                return store.savePersonal(day)
            }
        }
    }
}
