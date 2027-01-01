import SwiftUI

/// Hire, review and manage specialists. Present with `.sheet`.
/// Daily Planner is only introduced here; its preview and controls stay with the parent.
struct SpecialistPicker: View {
    let store: Store
    let preview: SpecialistPreview
    let onPlanner: () -> Void
    let onRun: (Specialist) -> Void
    @Environment(\.dismiss) private var dismiss
    @LocalState private var selection: Specialist
    @LocalState private var confirmingHire = false
    @LocalState private var confirmingRemoval = false
    @LocalState private var notice: String?

    init(store: Store, preview: SpecialistPreview, onPlanner: @escaping () -> Void,
         onRun: @escaping (Specialist) -> Void) {
        self.store = store
        self.preview = preview
        self.onPlanner = onPlanner
        self.onRun = onRun
        _selection = LocalState(initialValue: preview.role)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Agent HR").eyebrow()
                    Text("Specialists").font(.system(size: 24, weight: .semibold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(confirmingHire ? nil : KeyboardShortcut.cancelAction)
            }
            .padding(20)
            if let heard = preview.heard {
                Text(verbatim: "\(store.workspace.names.assistant) heard “\(heard)”" + (preview.mixed ? " · Extra speech ignored" : ""))
                    .lineLimit(2).padding(.horizontal, 20).padding(.bottom, 10)
            }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 6) {
                    ForEach(Specialist.allCases) { row($0) }
                }
                .padding(12)
                .frame(width: 210)
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView {
                        detail.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    actions(selection)
                        .controlSize(.large)
                        .disabled(store.connections.voice.phase != .idle)
                        .padding(14)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .id(selection)
            }
        }
        .frame(width: 680, height: 450)
        .font(.callout)
        .foregroundStyle(.white)
        .tint(.iris)
        .background(Color(red: 0.065, green: 0.075, blue: 0.17))
        .onAppear {
            if let announcement = preview.announcement {
                store.connections.voice.speak(announcement, allowReplay: false)
            }
        }
        .onChange(of: selection) {
            store.connections.voice.stop()
            confirmingHire = false
            notice = nil
        }
        .onDisappear { store.connections.voice.stop() }
    }

    private func row(_ role: Specialist) -> some View {
        let selected = role == selection
        let status = statusLabel(role)
        return Button { selection = role } label: {
            HStack(spacing: 10) {
                Image(systemName: icon(role)).foregroundStyle(Color.sky).frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(role.title).fontWeight(.medium)
                    Text(status).font(.caption).foregroundStyle(Color.mist)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(selected ? Color.iris.opacity(0.36) : .white.opacity(0.045), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(role.title), \(status)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var detail: some View {
        let role = selection
        let sample = example(role)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(role.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(role.purpose).foregroundStyle(Color.mist)
                Label(statusLabel(role), systemImage: statusIcon(role)).foregroundStyle(Color.sky)
            }
            section("Access", access(role))
            if let notice {
                Text(notice).foregroundStyle(Color.sky)
            }
            if store.connections.voice.enabled {
                DailyVoiceControls(voice: store.connections.voice, summary:
                    "\(role.title). \(role.purpose) Hiring is free. Live requests may cost extra. Review access and confirm on screen.")
            }
            section("Cost", "No fee to hire. Sample work stays on this Mac. With a connected model, its usage limits and costs apply when you send a request.")
            VStack(alignment: .leading, spacing: 8) {
                Text("Fictional example").eyebrow()
                Text("You give: \(sample.input)")
                Text("You get: \(sample.output)")
            }
            .textSelection(.enabled)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.iris.opacity(0.13), in: .rect(cornerRadius: 12))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func actions(_ role: Specialist) -> some View {
        if role == .planner {
            Button(store.workspace.status(of: role) == .available ? "Preview Daily Planner" : "Go to Daily Planner") {
                dismiss()
                onPlanner()
            }
            .buttonStyle(.borderedProminent)
        } else {
            switch store.workspace.status(of: role) {
            case .available:
                if confirmingHire {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hire \(role.title)? It gets only the access listed above.")
                        HStack {
                            Button("Cancel") { confirmingHire = false }
                                .keyboardShortcut(.cancelAction)
                            Button("Confirm hire") {
                                if change(role, to: .active, done: "\(role.title) hired.") { confirmingHire = false }
                            }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: .command)
                        }
                    }
                } else {
                    Button("Hire \(role.title)…") {
                        notice = nil
                        confirmingHire = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .active:
                HStack {
                    Button("Run") {
                        guard store.workspace.status(of: role) == .active else { return }
                        dismiss()
                        onRun(role)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    Button("Pause") { change(role, to: .paused, done: "\(role.title) paused.") }
                    Spacer()
                    removeButton(role)
                }
            case .paused:
                HStack {
                    Button("Resume") { change(role, to: .active, done: "\(role.title) resumed.") }
                        .buttonStyle(.borderedProminent)
                    Spacer()
                    removeButton(role)
                }
            }
        }
    }

    private func removeButton(_ role: Specialist) -> some View {
        Button("Remove…", role: .destructive) { confirmingRemoval = true }
            .accessibilityLabel("Remove \(role.title)")
            .confirmationDialog("Remove \(role.title)?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                Button("Remove \(role.title)", role: .destructive) {
                    change(role, to: .available, done: "\(role.title) removed.")
                }
            } message: {
                Text("You can hire this specialist again later.")
            }
    }

    @discardableResult
    private func change(_ role: Specialist, to status: HireStatus, done: String) -> Bool {
        guard let next = store.workspace.changing(role, to: status), store.save(next) else {
            // Reported here; clearing the flag stops the window alert from queuing behind this sheet.
            store.saveFailed = false
            notice = "Couldn’t save. Nothing changed. Check free space and folder permissions, or reopen AxisZero OS, then try again."
            AccessibilityNotification.Announcement(notice ?? "").post()
            return false
        }
        notice = done
        AccessibilityNotification.Announcement(done).post()
        return true
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).eyebrow()
            Text(text).foregroundStyle(Color.mist)
        }
    }

    private func statusLabel(_ role: Specialist) -> String {
        switch store.workspace.status(of: role) {
        case .available: "Available"
        case .active: "Hired"
        case .paused: "Paused"
        }
    }

    private func statusIcon(_ role: Specialist) -> String {
        switch store.workspace.status(of: role) {
        case .available: "plus.circle"
        case .active: "checkmark.circle"
        case .paused: "pause.circle"
        }
    }

    private func icon(_ role: Specialist) -> String {
        switch role {
        case .planner: "calendar"
        case .email: "envelope"
        case .research: "magnifyingglass"
        case .notes: "note.text"
        }
    }

    private func access(_ role: Specialist) -> String {
        switch role {
        case .planner:
            "Saved tasks, hours and busy times you share. Hiring grants no calendar, mail or file access. Nothing is booked or sent."
        case .email:
            "Only the text you give it. No mailbox or contacts. It drafts and never sends."
        case .research:
            "Only the text you give it. No web browsing or files. Check facts before relying on them."
        case .notes:
            "Only the text you give it. No files or other notes apps."
        }
    }

    private func example(_ role: Specialist) -> (input: String, output: String) {
        switch role {
        case .planner:
            ("A revised quote due at noon, and a 9:30 team meeting.",
             "A suggested start time that avoids the meeting and meets the deadline.")
        case .email:
            ("“Tell Sam at Example Co. the quote will arrive Friday.”",
             "“Hi Sam, a quick update: you’ll have the quote on Friday. Thank you for your patience.”")
        case .research:
            ("“Compare these two made-up offers: Plan A is $20 monthly, Plan B is $200 yearly.”",
             "Plan A costs $240 a year, so Plan B saves $40 if you stay all year.")
        case .notes:
            ("“met w/ Alex, launch moved to May, I send agenda Tue”",
             "Decision: launch moved to May. Action: you send the agenda on Tuesday.")
        }
    }
}
