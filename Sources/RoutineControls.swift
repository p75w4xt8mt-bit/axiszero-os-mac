import SwiftUI

/// The overdue prompt, the next run and the reminder editor. Reminders show in the app; Mac notifications are opt-in.
struct RoutineControls: View {
    @Bindable var store: Store
    let openRole: (Specialist) -> Void

    var body: some View {
        // Redraws each minute and after wake. Nothing runs in the background.
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 8) {
                if let due = store.workspace.duePrompt(at: context.date) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Reminder: \(due.target.title)", systemImage: "bell")
                            .fontWeight(.medium)
                        HStack {
                            Button("Open") { open(due) }.buttonStyle(.borderedProminent)
                            Button("Skip") { _ = store.save(store.workspace.advancingPrompt(due.id, at: Date())) }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.iris.opacity(0.2), in: .rect(cornerRadius: 12))
                }
                HStack {
                    Button("Reminders…", systemImage: "bell") { store.editingRoutine = true }
                    Text(upcoming(after: context.date)).foregroundStyle(Color.mist)
                }
            }
            .font(.callout)
        }
        .disabled(store.connections.voice.phase != .idle)
        .sheet(isPresented: $store.editingRoutine, onDismiss: { store.connections.voice.stop() }) {
            RoutineEditor(store: store)
        }
    }

    private func upcoming(after date: Date) -> String {
        let runs = (store.workspace.routinePrompts ?? []).filter { !$0.paused }
            .compactMap { prompt in prompt.next().map { (prompt.target.title, $0) } }
            .filter { $0.1 > date }
        guard let first = runs.min(by: { $0.1 < $1.1 }) else { return "No upcoming reminder." }
        return "Next: \(first.0), \(first.1.formatted(date: .abbreviated, time: .shortened))"
    }

    private func open(_ prompt: RoutinePrompt) {
        guard store.save(store.workspace.advancingPrompt(prompt.id, at: Date())) else { return }
        switch prompt.target {
        case .morning: store.routine = .morning
        case .evening: store.routine = .evening
        case .specialist(let role): openRole(role)
        }
    }
}

private struct RoutineEditor: View {
    let store: Store
    @Environment(\.dismiss) private var dismiss
    @LocalState private var draft = RoutinePrompt()
    @LocalState private var removing: RoutinePrompt?
    @LocalState private var message: String?

    private var prompts: [RoutinePrompt] { store.workspace.routinePrompts ?? [] }
    private var changing: Bool { prompts.contains { $0.id == draft.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Reminders").font(.system(size: 24, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if RoutineAlerts.available {
                Text("A reminder only offers to open something. Nothing runs, books or changes your tasks.")
                    .foregroundStyle(Color.mist)
                Toggle("Mac notifications", isOn: Binding(get: { store.alerts.enabled }, set: store.notify))
                    .disabled(store.alerts.requesting)
                Text(alertStatus).foregroundStyle(store.alerts.issue == nil ? Color.mist : Color.sky)
                if store.alerts.issue == .blocked {
                    Button("Open Notification Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                }
            } else {
                Text("A reminder only offers to open something, and only while AxisZero is open. Nothing runs, books or changes your tasks.")
                    .foregroundStyle(Color.mist)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(prompts) { row($0) }
                    Divider()
                    form
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let message {
                Text(message).foregroundStyle(Color.sky)
            }
        }
        .padding(20)
        .frame(width: 600, height: 500)
        .onAppear {
            if let request = store.routineRequest, draft.apply(spoken: request) {
                message = "Check the schedule and time before saving."
            }
            store.routineRequest = nil
        }
        .font(.callout)
        .foregroundStyle(.white)
        .tint(.iris)
        .background(Color(red: 0.065, green: 0.075, blue: 0.17))
        .confirmationDialog("Remove this reminder?", isPresented: Binding(get: { removing != nil },
                            set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { prompt in
            Button("Remove \(prompt.target.title) reminder", role: .destructive) {
                if save(store.workspace.removingPrompt(prompt.id), "Reminder removed."), draft.id == prompt.id {
                    draft = RoutinePrompt()
                }
            }
        }
    }

    private var alertStatus: String {
        if store.alerts.requesting { return "Waiting for macOS to check notification access…" }
        guard store.alerts.enabled else { return "Off. Reminders show only while AxisZero is open." }
        switch store.alerts.issue {
        case .blocked: return "Notifications are off for this app. Turn on Allow notifications in System Settings. Reminders still appear in My tasks."
        case .unavailable: return "macOS couldn’t enable notifications for this copy. Reminders still appear in My tasks. Switch off and on to retry."
        case .failed: return "Couldn’t schedule Mac notifications. Reminders still show while AxisZero is open."
        case nil: return "Your Mac can alert you even after you quit. Alerts hide the reminder’s name. Open My tasks to see it."
        }
    }

    private func row(_ prompt: RoutinePrompt) -> some View {
        let title = prompt.target.title
        let next = prompt.next()?.formatted(date: .abbreviated, time: .shortened) ?? "unknown"
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(title) · \(prompt.weekday.map { "Every " + Self.days[$0 - 1] } ?? "Daily")")
                .fontWeight(.medium)
            Text(prompt.paused ? "Paused" : "Next run: \(next)").foregroundStyle(Color.mist)
            HStack {
                Button(prompt.paused ? "Resume" : "Pause") {
                    save(store.workspace.pausingPrompt(prompt.id, !prompt.paused, at: Date()),
                         prompt.paused ? "Reminder resumed." : "Reminder paused.")
                }
                .accessibilityLabel("\(prompt.paused ? "Resume" : "Pause") \(title) reminder")
                Button("Skip next") {
                    save(store.workspace.advancingPrompt(prompt.id, at: Date()), "Skipped one run.")
                }
                .disabled(prompt.paused)
                .accessibilityLabel("Skip next \(title) reminder")
                Button("Change") { draft = prompt; message = nil }
                    .accessibilityLabel("Change \(title) reminder")
                Button("Remove…", role: .destructive) { removing = prompt }
                    .accessibilityLabel("Remove \(title) reminder")
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(changing ? "Change reminder" : "New reminder").eyebrow()
            Picker("Open", selection: $draft.target) {
                ForEach(RoutinePrompt.Target.all, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Repeat", selection: $draft.weekday) {
                Text("Daily").tag(Int?.none)
                ForEach(1...7, id: \.self) { Text("Every " + Self.days[$0 - 1]).tag(Int?.some($0)) }
            }
            DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
            if let next = nextOnSave {
                Text("Next after saving · \(next.formatted(date: .abbreviated, time: .shortened))")
            }
            GuidedDictation(voice: store.connections.voice, label: "schedule") { heard in
                message = draft.apply(spoken: heard) ? "Check the fields, then save."
                    : "No schedule heard. Try “email every Monday at 9 am”."
            }
            HStack {
                Button(changing ? "Save change" : prompts.contains { $0.target == draft.target }
                       ? "Replace reminder" : "Add reminder") {
                    guard !changing || !prompts.contains(where: { $0.target == draft.target && $0.id != draft.id }) else {
                        message = "That reminder already exists. Change it separately."
                        return
                    }
                    if save(store.workspace.saving(draft, at: Date()), "Reminder saved.") { draft = RoutinePrompt() }
                }
                .disabled(store.connections.voice.phase != .idle)
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                if changing {
                    Button("Stop changing") { draft = RoutinePrompt(); message = nil }
                }
            }
        }
    }

    private static let days = Calendar(identifier: .gregorian).weekdaySymbols

    private var nextOnSave: Date? {
        var updated = draft
        updated.acknowledged = Date()
        return updated.paused ? nil : updated.next()
    }

    /// A date without a DST gap carries the wall-clock time through the picker.
    private var time: Binding<Date> {
        let calendar = Calendar(identifier: .gregorian)
        return Binding {
            calendar.date(from: DateComponents(year: 2001, month: 1, day: 15,
                                               hour: draft.minute / 60, minute: draft.minute % 60)) ?? Date()
        } set: {
            let parts = calendar.dateComponents([.hour, .minute], from: $0)
            draft.minute = parts.hour! * 60 + parts.minute!
        }
    }

    @discardableResult
    private func save(_ next: Workspace, _ done: String) -> Bool {
        let saved = store.save(next)
        // Reported here; the window alert would queue behind this sheet.
        if !saved { store.saveFailed = false }
        message = saved ? done : "Couldn’t save. Nothing changed. Check free space and permissions, or reopen AxisZero OS."
        AccessibilityNotification.Announcement(message ?? "").post()
        return saved
    }
}
