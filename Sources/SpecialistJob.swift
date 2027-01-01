import SwiftUI

/// Brain dump reuses the action review without requiring a specialist hire.
struct SpecialistJob: View {
    let store: Store
    let role: Specialist
    var dump: String?
    @LocalState private var useModel = false
    @LocalState private var savingNote = false
    @LocalState private var sharing = false
    private var jobInput: String { role == .research ? "Source A:\n\(first)\nSource B:\n\(second)" : first }
    @Environment(\.dismiss) private var dismiss
    @LocalState private var first = ""
    @LocalState private var second = ""
    @LocalState private var result: SpecialistDraft?
    @LocalState private var actions: [MeetingAction] = []
    @LocalState private var reply = ""
    @LocalState private var correction = ""
    @LocalState private var issue: String?
    @LocalState private var notice: String?
    @LocalState private var pending: Task<Void, Never>?
    @LocalState private var sample = false
    @LocalState private var confirming = false
    @LocalState private var proposal: (original: PersonalDay, next: PersonalDay)?

    private var voice: AxisZeroVoice { store.connections.voice }
    private var live: Bool { store.connections.mode != .sample && (dump == nil || useModel) }
    private var canRun: Bool { dump != nil ? role == .notes : store.workspace.status(of: role) == .active }
    private var size: Int { first.utf8.count + second.utf8.count }
    private var valid: Bool {
        size <= SpecialistDraft.inputLimit && !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (role != .research || !second.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        EditorSheet(heading: dump == nil ? role.title : "Brain dump", problem: issue, failed: false) {
            if let result {
                if sample { Text("Fictional example · On this Mac").eyebrow() }
                review(result)
            } else {
                if dump != nil {
                    Text("Start with one task per line. Select what to keep in the next step. Nothing goes into Brain unless you save a note.")
                    if store.connections.mode != .sample {
                        Toggle("Use my model to organize text and suggest priorities", isOn: $useModel)
                            .disabled(pending != nil)
                    }
                } else { Text(role.purpose) }
                if live || role == .notes {
                    input(dump != nil ? "Ideas and tasks" : role == .research ? "Source A" : role == .notes ? "Meeting notes" : "Message and reply instructions", $first)
                    if role == .research { input("Source B", $second) }
                    Text("\(size) / \(SpecialistDraft.inputLimit) bytes").foregroundStyle(size > SpecialistDraft.inputLimit ? Color.orange : Color.mist)
                }
                if live {
                    Text("Send only the text above to \(store.connections.mode.recipient). Usage charges may apply. Review personal information first.")
                    if dump == nil {
                        Button("Include Brain notes…") { sharing = true }
                            .disabled(!valid || pending != nil || voice.phase != .idle)
                    }
                } else {
                    #if FIRST_USE
                    Text(role == .notes ? "Offline list · Enter one task per line." : "Try the local example. Custom AI requests are off for this test.")
                    #else
                    Text(role == .notes ? "Offline list · Enter one task per line. Connect a model to extract actions from a transcript." : "Try an example offline. Connect a model to work with your own text.")
                    #endif
                }
                if dump != nil {
                    Button("Save as note…") { savingNote = true }
                        .disabled(first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pending != nil || voice.phase != .idle)
                } else {
                    Button("Try fictional example", action: example)
                        .disabled(pending != nil || voice.phase != .idle)
                }
            }
            if let notice { Text(verbatim: notice).foregroundStyle(Color.sky) }
        } actions: {
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            if let pending {
                ProgressView().controlSize(.small)
                Button("Cancel request") { pending.cancel() }
            } else if result != nil {
                Button("Back") {
                    voice.stop()
                    result = nil
                    issue = nil
                    notice = nil
                    correction = ""
                }
                if role == .notes && !sample {
                    Button("Review tasks", action: reviewTasks)
                        .disabled(!actions.contains(where: \.selected) || voice.phase != .idle)
                        .buttonStyle(.borderedProminent)
                }
            } else if live || role == .notes {
                Button(live ? "Send to model" : "Preview tasks") { run() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!valid || voice.phase != .idle)
            }
        }
        .alert("Add selected tasks to My tasks?", isPresented: $confirming, presenting: proposal) { reviewed in
            Button("Add tasks") { commit(reviewed) }
            Button("Cancel", role: .cancel) {}
        } message: { reviewed in
            let count = reviewed.next.tasks.count - reviewed.original.tasks.count
            Text("Adds \(count) \(count == 1 ? "task" : "tasks") to your personal workspace. Nothing is booked.")
        }
        .onAppear { if let dump, first.isEmpty { first = dump } }
        .onChange(of: actions) { issue = nil }
        .sheet(isPresented: $sharing) {
            BrainContext(store: store, role: role, input: jobInput) { run(reviewed: $0) }
        }
        .sheet(isPresented: $savingNote) { BrainView(store: store, command: .remember(first)) }
        .onDisappear { pending?.cancel(); voice.stop() }
    }

    private func input(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.headline)
            TextEditor(text: text)
                .frame(height: 96)
                .accessibilityLabel(label)
            if voice.enabled {
                GuidedDictation(voice: voice, label: label.lowercased()) {
                    text.wrappedValue = VoiceAPI.appending($0, to: text.wrappedValue)
                }
            }
        }
        .disabled(pending != nil)
    }

    @ViewBuilder private func review(_ draft: SpecialistDraft) -> some View {
        switch draft {
        case .email(let summary, _):
            Text(verbatim: summary).textSelection(.enabled)
            input("Reply", $reply)
            Button("Copy reply", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                notice = NSPasteboard.general.setString(reply, forType: .string) ? "Copied. Nothing sent." : "Couldn’t copy."
            }.disabled(reply.isEmpty)
            if voice.enabled && !reply.isEmpty && reply.count <= VoiceAPI.speechLimit {
                DailyVoiceControls(voice: voice, summary: reply)
            }
        case .research(let comparison, let a, let b, let questions):
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: comparison)
                Text("Source A").eyebrow()
                Text(verbatim: a)
                Text("Source B").eyebrow()
                Text(verbatim: b)
                Text("Check before deciding").eyebrow()
                Text(verbatim: questions)
            }.textSelection(.enabled)
            if voice.enabled { DailyVoiceControls(voice: voice, summary: comparison) }
        case .notes:
            if actions.isEmpty {
                Text("No explicit tasks found. Try clearer notes.")
            } else {
                Text(sample ? "Practice changing a date. This example can’t save tasks." : "Choose what belongs on your list. Review owners and dates. Deadlines are optional.")
                ForEach(actions.indices, id: \.self) { i in
                    actionRow(i)
                }
                TextField("Move the first one to Friday", text: $correction)
                if voice.enabled {
                    GuidedDictation(voice: voice, label: "a date change") { correction = $0 }
                }
                Button("Preview date change", action: changeDate).disabled(correction.isEmpty)
                if voice.enabled {
                    DailyVoiceControls(voice: voice, summary: "\(actions.count) proposed \(actions.count == 1 ? "task" : "tasks"), \(actions.filter(\.selected).count) selected. Review on screen.")
                }
            }
        }
    }

    private func actionRow(_ i: Int) -> some View {
        VStack(alignment: .leading) {
            Toggle("Task \(i+1)", isOn: $actions[i].selected)
            TextField("Task title", text: $actions[i].title)
            if dump != nil || actions[i].priority != nil {
                Picker("Priority", selection: Binding(get: { actions[i].priority ?? .normal },
                                                     set: { actions[i].priority = $0 })) {
                    ForEach(DayTask.Priority.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
            }
            TaskOwnerField(owner: $actions[i].owner)
            if actions[i].selected && !sample {
                let matches = MeetingAction.matches(actions[i].title, in: store.workspace.personal?.tasks ?? [], earlier: actions[..<i])
                if !matches.isEmpty {
                    TaskMatchReview(matches: matches, kept: $actions[i].keptMatches) { actions[i].selected = false }
                }
            }
            Text(verbatim: "Date in notes · \(actions[i].when ?? "Unspecified")").foregroundStyle(Color.mist)
            DatePicker("Work on", selection: Binding(get: { actions[i].planned.date ?? Date() },
                       set: { actions[i].planned = TaskDay($0) }), displayedComponents: .date)
            Toggle("Set a deadline", isOn: Binding(get: { actions[i].due != nil },
                   set: { actions[i].due = $0 ? actions[i].planned : nil }))
            if actions[i].due != nil {
                DatePicker("Due", selection: Binding(get: { actions[i].due?.date ?? Date() },
                           set: { actions[i].due = TaskDay($0) }), displayedComponents: .date)
            }
            Divider()
        }
    }

    private func changeDate() {
        guard let date = MeetingAction.correction(correction, now: Date()), actions.indices.contains(date.index) else {
            issue = "Try “Move the first one to Friday” or use Work on."
            return
        }
        actions[date.index].planned = date.planned
        correction = ""
        issue = nil
        notice = "Task \(date.index+1) updated in the preview. Check Work on before saving."
    }

    private func show(_ draft: SpecialistDraft, example: Bool = false) {
        issue = nil
        notice = nil
        sample = example
        if case .notes(let items) = draft { actions = items }
        if case .email(_, let text) = draft { reply = text }
        result = draft
    }

    private func example() {
        voice.stop()
        switch role {
        case .notes: show(.notes([MeetingAction(title: "Send the agenda", owner: "You", when: "Tuesday"),
                                  MeetingAction(title: "Review the quote", owner: "Alex", when: nil)]), example: true)
        case .email: show(.email(summary: "Sam needs an update on the quote.", reply: "Hi Sam, I’ll send the quote on Friday. Thanks for your patience."), example: true)
        case .research: show(.research(comparison: "Plan A costs $240 over twelve months. Plan B costs $40 less.", first: "$20 monthly", second: "$200 yearly", questions: "Can you cancel early?"), example: true)
        case .planner: break
        }
    }

    private func run(reviewed: BrainSelection? = nil) {
        guard valid, pending == nil, canRun else { return }
        if !live {
            let titles = first.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard titles.count <= 12 else { issue = "Review up to 12 lines at a time."; return }
            show(.notes(titles.map { MeetingAction(title: $0, owner: nil, when: nil) }))
            return
        }
        let a = first, b = second
        let input = jobInput
        issue = nil
        pending = Task {
            defer { pending = nil }
            do {
                let extra = dump == nil ? "" : " Group related actions together. Add a priority field to each item with value high, normal or low."
                let text = try await store.connections.respond(SpecialistDraft.instructions(role) + extra, input, reviewed: reviewed)
                try Task.checkCancellation()
                guard canRun else { return }
                show(try SpecialistDraft.parse(text, role: role, first: a, second: b))
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
        }
    }

    private func reviewTasks() {
        guard !sample, role == .notes, canRun else { return }
        let original = store.workspace.personal ?? PersonalDay()
        do {
            var next = try MeetingAction.adding(actions, to: original)
            guard next.tasks.count > original.tasks.count else { return }
            next.showingTasks = true
            issue = nil
            proposal = (original, next)
            confirming = true
        } catch { issue = error.localizedDescription }
    }

    private func commit(_ reviewed: (original: PersonalDay, next: PersonalDay)) {
        guard !sample, role == .notes, canRun else { return }
        guard (store.workspace.personal ?? PersonalDay()) == reviewed.original else {
            issue = "My tasks changed. Review the matches again."
            return
        }
        guard store.savePersonal(reviewed.next) else {
            store.saveFailed = false
            issue = "Couldn’t save. Check disk space or reopen after an outside edit."
            return
        }
        dismiss()
    }
}
