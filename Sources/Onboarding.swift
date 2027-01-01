import SwiftUI

struct Onboarding: View {
    let store: Store
    @LocalState private var editing: Bool
    @LocalState private var names: Names
    @LocalState private var draftFailed = false
    @FocusState private var focus: Field?

    private enum Field { case workspace, assistant }

    init(store: Store) {
        self.store = store
        let workspace = store.workspace
        // A saved draft means setup was open or cancelled: go straight back to the form.
        _editing = LocalState(initialValue: workspace.setupComplete || workspace.draft != nil)
        _names = LocalState(initialValue: workspace.draft ?? workspace.names)
    }

    var body: some View {
        HStack(spacing: 32) {
            VStack(spacing: 14) {
                Orbit().frame(height: 215)
                Text("Agent HR").eyebrow()
                Text("Hello, I’m \(names.resolved.assistant).")
                    .font(.system(size: 34, weight: .medium, design: .serif))
                    .multilineTextAlignment(.center)
                Text(editing ? "You can change these names anytime."
                             : "I’ll help you plan your first morning.")
                    .foregroundStyle(Color.mist).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity)
            Group {
                if editing { form } else { welcome }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Welcome").eyebrow()
                Spacer()
                PrivacyButton()
            }
            title("Meet your first assistant")
            note("Name your workspace, start a private task list or try a sample morning plan.")
            sampleNote
            #if FIRST_USE
            note("First use · Local only. Use fictional names and tasks. No sign-in, keys or device permissions are needed.")
                .font(.callout)
            #else
            note("Start on this Mac. Bring your own model when you want AI help. Try Mac voice or use your ElevenLabs credits.")
                .font(.callout)
            #endif
            Button(action: begin) {
                Text("Set up my workspace").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            Button("Plan my day with a guide") {
                var next = store.workspace
                next.leaveSetup()
                next.personal = next.personal ?? PersonalDay()
                next.personal?.showingTasks = true
                if store.save(next) {
                    store.settingUp = false
                    store.localCommand = .guide
                }
            }
            Button("Start with my tasks") {
                var next = store.workspace
                next.leaveSetup()
                next.personal = PersonalDay()
                if store.save(next) { store.settingUp = false }
            }
            .frame(maxWidth: .infinity)
            Button("Skip to Sample mode", action: leave).frame(maxWidth: .infinity)
                .buttonStyle(.plain).foregroundStyle(Color.sky).keyboardShortcut(.cancelAction)
        }.controlSize(.large)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(store.workspace.setupComplete ? "Edit setup" : "Setup").eyebrow()
            title("Choose your names")
            field("Workspace name", $names.workspace, .workspace, fallback: Names().workspace)
            field("Assistant name", $names.assistant, .assistant, fallback: Names().assistant)
            if draftFailed {
                Text("Changes couldn’t be saved. Check free space and permissions. If the file changed elsewhere, reopen AxisZero OS.")
                    .foregroundStyle(.orange)
            } else {
                note("Leave a name blank to use its default.")
            }
            HStack {
                if !store.workspace.setupComplete {
                    Button("Back") { editing = false }
                }
                if draftFailed && store.workspace.setupComplete {
                    Button("Discard unsaved edits", role: .destructive) { store.settingUp = false }
                } else {
                    Button("Cancel", action: leave).keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            if !store.workspace.setupComplete {
                Button("Skip to Sample mode", action: leave)
                    .buttonStyle(.plain).foregroundStyle(Color.sky)
            }
        }
        .controlSize(.large)
        .onAppear { focus = .workspace }
        .onChange(of: names) { _, next in
            var workspace = store.workspace
            workspace.editDraft(next)
            if let draft = workspace.draft, draft != next { names = draft }
            if !draftFailed { _ = persist(workspace) }
        }
    }

    private var sampleNote: some View {
        Label("Fictional schedule and local replies. No account, microphone or payment needed.", systemImage: "lock")
            .font(.callout).foregroundStyle(Color.mist).fixedSize(horizontal: false, vertical: true)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 28, weight: .medium, design: .serif))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.mist).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    private func field(_ label: String, _ text: Binding<String>, _ id: Field, fallback: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.callout).accessibilityHidden(true)
            TextField(label, text: text, prompt: Text(fallback))
                .accessibilityLabel(label).textFieldStyle(.roundedBorder).focused($focus, equals: id)
        }
    }

    private func begin() {
        var next = store.workspace
        next.editDraft(names)
        guard store.save(next) else { return }
        draftFailed = false
        editing = true
    }

    private func save() {
        var next = store.workspace
        next.editDraft(names)
        let firstSetup = !next.setupComplete
        next.saveSetup()
        if persist(next) {
            store.settingUp = false
            if firstSetup { store.connections.presented = true }
        }
    }

    /// Skip and Cancel keep setup open if saving fails so the choice can be retried.
    private func leave() {
        var next = store.workspace
        next.editDraft(names)
        next.leaveSetup()
        if next == store.workspace || persist(next) { store.settingUp = false }
    }

    private func persist(_ next: Workspace) -> Bool {
        if store.save(next) { return true }
        // The setup sheet covers the main window's save alert.
        if store.workspace.setupComplete { store.saveFailed = false }
        draftFailed = true
        return false
    }
}

struct PrivacyButton: View {
    @LocalState private var showing = false

    var body: some View {
        Button("Privacy…") { showing = true }
            .sheet(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Your data in AxisZero").font(.title2.bold())
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("This Mac keeps your workspace, tasks and Brain notes in readable files. Backups include notes and saved sales records. Keep copies private. AxisZero has no analytics service.")
                            #if FIRST_USE
                            Text("First Use has its own workspace. It can open and save files you choose. Use fictional data for this test.")
                            #else
                            Text("Your provider receives the work you submit. Ask includes up to three recent exchanges. Send once includes the full notes you select. Providers set their own fees and retention.")
                            Text("ChatGPT connects in your browser. OpenAI receives an installation ID. AxisZero requests profile and email access for account selection. Mac Keychain holds sign-in tokens, labels and saved keys. Disconnect the active account or remove keys in Connections.")
                            Text("Claude Code handles its own sign-in. AxisZero checks account and billing details in memory and sends approved work through your local Claude Code installation. Manage that sign-in in Claude Code.")
                            Text("Standard voice uses on-device speech. Enhanced voice shares audio and playback text with ElevenLabs and can send recognized turns to your model. Calendars you select supply busy times. Events you approve can sync.")
                            #endif
                            Text("See PRIVACY.md in the source folder for removal steps. For privacy questions email dukeonai@agentmail.to without sensitive details. AgentMail receives the message and AI may help sort it or draft a reply.")
                        }.textSelection(.enabled)
                    }
                    Button("Done") { showing = false }.keyboardShortcut(.cancelAction)
                }.padding(22).frame(width: 510, height: 415)
            }
    }
}
