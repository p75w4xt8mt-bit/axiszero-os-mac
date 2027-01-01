import SwiftUI
import UniformTypeIdentifiers

struct AgentHR: View {
    @Bindable var store: Store
    private var connections: Connections { store.connections }
    private var voice: AxisZeroVoice { connections.voice }
    private var live: Bool { connections.mode != .sample }
    private var provider: String { connections.mode.label }
    @LocalState private var spokenReply: String?
    @LocalState private var sharing = false

    @LocalState private var request = ""
    @FocusState private var requestFocused: Bool
    @LocalState private var interview = HiringInterview()
    @LocalState private var rolePreview: SpecialistPreview?
    @LocalState private var queuedRole: Specialist?
    @LocalState private var runningRole: Specialist?
    @LocalState private var preview: PlannerPreview?
    @LocalState private var choosingPack = false
    @LocalState private var salesOffer: SalesPack?
    @LocalState private var showingSales = false
    @LocalState private var voicePicker = false
    @LocalState private var missedCommand: String?
    @LocalState private var removingPack = false
    @LocalState private var notice: String?
    @LocalState private var draft: String?
    private var paused: Bool { store.workspace.plannerPaused == true }
    @LocalState private var confirmingRemoval = false
    @LocalState private var pending: Task<Void, Never>?
    @LocalState private var cancelling = false

    private var plannerInstalled: Bool { store.workspace.plannerVersion == 1 }
    private var canDraft: Bool { HiringInterview.canDraft(in: store.workspace) }
    private var submission: String { request.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSubmit: Bool {
        !voice.conversing && pending == nil && preview == nil && !submission.isEmpty &&
            submission.utf8.count <= HiringInterview.textLimit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Orbit().frame(height: preview != nil ? 60 : live ? 82 : plannerInstalled ? 136 : 185)
            Text("Agent HR").eyebrow()
            Text(store.workspace.names.assistant)
                .font(.system(size: 31, weight: .semibold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if preview?.pack == nil {
                ForEach(interview.turns) { turn in
                    Text("You").eyebrow()
                    Text(verbatim: turn.request)
                    Text("Agent HR").eyebrow()
                    Text(verbatim: turn.reply).foregroundStyle(Color.mist).textSelection(.enabled)
                }
            }
            composer
            if let missedCommand, voice.guidingPack && voice.conversing {
                Text("I heard “\(missedCommand)”. Say or click “Try sample” to continue.")
                    .foregroundStyle(Color.mist)
            }
            if let notice {
                Text(verbatim: notice).foregroundStyle(Color.mist)
            }
            if let preview {
                plannerPreview(preview)
            }
            if plannerInstalled && preview == nil && !voice.conversing {
                plannerControls
            }
            if let draft, preview == nil {
                Text("Daily Planner draft · \(live ? "Your submitted text" : "Sample")").eyebrow()
                Text(verbatim: draft).textSelection(.enabled)
            }
        }
        .font(.callout)
        .frame(minWidth: 268, maxWidth: 408, alignment: .topLeading)
        .tint(.iris)
        .panel()
        .sheet(item: $rolePreview, onDismiss: {
            if let queuedRole { runningRole = queuedRole }
            queuedRole = nil
        }) { selection in
            SpecialistPicker(store: store, preview: selection, onPlanner: {
                if plannerInstalled { notice = "Daily Planner controls are below the pack library." }
                else { openPreview() }
            }) { queuedRole = $0 }
        }
        .sheet(item: $runningRole) { role in
            SpecialistJob(store: store, role: role)
        }
        .sheet(item: $salesOffer, onDismiss: { voice.stop() }) { pack in
            SalesInstall(store: store, pack: pack, guided: voicePicker)
        }
        .sheet(isPresented: $showingSales) { SalesDesk(store: store) }
        .sheet(isPresented: $sharing) {
            BrainContext(store: store, role: .planner, input: submission) { runPlanner(reviewed: $0) }
        }
        .sheet(item: $store.localCommand, onDismiss: { voice.stop() }) { command in
            switch command {
            case .guide:
                CommandGuide(store: store) { request = $0 }
            case .capture(let text):
                let day = store.workspace.personal ?? PersonalDay()
                TaskEditor(task: .capture(text), isNew: true, voice: voice, brain: store.brain, capture: text, existing: day.tasks) { task in
                    var next = day
                    next.showingTasks = true
                    next.tasks.append(task)
                    return store.savePersonal(next)
                }
            case .dump(let text): SpecialistJob(store: store, role: .notes, dump: text)
            case .search, .remember, .forget: BrainView(store: store, command: command)
            }
        }
        .background(Color(red: 0.075, green: 0.075, blue: 0.18), in: .rect(cornerRadius: 24))
        .fileImporter(isPresented: $choosingPack, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): reviewPack(url, guided: voicePicker)
            case .failure(let error) where (error as? CocoaError)?.code == .userCancelled: break
            case .failure: notice = "Couldn’t open the file. Choose a local AxisZero pack."
            }
        }
        .fileDialogMessage(voicePicker ? (voice.isStandard ? "Hear the pack settings on your Mac. Approval stays on screen." : "Open and listen uses ElevenLabs credits. You’ll hear the pack settings. Then say “Try sample” or “Cancel.” Approval stays on screen.") : "Choose an AxisZero pack to review before installation.")
        .fileDialogConfirmationLabel(voicePicker ? "Open and listen" : "Open")
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, url.isFileURL, canOpenPack else { return false }
            reviewPack(url)
            return true
        }
        .onChange(of: connections.presented) { _, open in
            if open { cancelWork() }
        }
        .onChange(of: store.requestedRole) {
            if let role = store.requestedRole {
                store.requestedRole = nil
                showRoles(role)
            }
        }
        .onChange(of: voice.enabled) { if !voice.enabled { spokenReply = nil } }
        .onChange(of: voice.conversing) { if !voice.conversing { missedCommand = nil } }
        .onDisappear(perform: cancelWork)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if preview?.pack == nil {
                Button("What can I do?", systemImage: "questionmark.circle") { store.localCommand = .guide }
                    .disabled(!canOpenPack)
                if store.workspace.showingTasks {
                    Text("Try “Brief me on my day” or “Review my day”. Both open here without sending tasks to a chat model.")
                        .foregroundStyle(Color.mist)
                }
                if live {
                    if connections.mode == .plan {
                        HStack {
                            Text("Using ChatGPT plan")
                            Link("Manage usage", destination: URL(string: "https://chatgpt.com/settings/usage")!)
                                .foregroundStyle(Color.sky)
                        }
                    } else if case .claude = connections.mode {
                        Text(connections.mode.label).foregroundStyle(Color.sky)
                    } else {
                        Text("\(provider) · API charges may apply")
                            .foregroundStyle(Color.sky)
                    }
                    Text("Ask sends text and recent chat to \(connections.mode.recipient). Draft plan sends this field and any focus length. Leave out sensitive details.")
                        .foregroundStyle(Color.mist)
                }
                HStack(spacing: 8) {
                    TextField("Ask Agent HR", text: $request, prompt: Text("Type a request"),
                              axis: !live ? .horizontal : .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Agent HR request or transcript")
                        .focused($requestFocused)
                        .disabled(voice.conversing || pending != nil || preview != nil)
                        .onSubmit { if !live { ask() } }
                    Button("Ask", action: ask)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canSubmit)
                }
                .font(.system(size: 15))
                .controlSize(.large)
                if submission.utf8.count > HiringInterview.textLimit {
                    Text("Shorten your request to \(HiringInterview.textLimit) bytes.").foregroundStyle(Color.mist)
                }
            }
            if voice.enabled {
                VoiceControls(voice: voice, transcript: $request, canListen: preview == nil,
                              canGuidePack: preview?.pack != nil && preview?.verified == false,
                              recipient: connections.mode.recipient) {
                    if let preview { guidePack(preview) } else { startConversation() }
                }
                .disabled(pending != nil)
                if let spokenReply, pending == nil, !voice.conversing {
                    Button(voice.isStandard ? "Read aloud on Mac" : "Read aloud · ElevenLabs credits", systemImage: "speaker.wave.2") {
                        voice.speak(spokenReply)
                    }
                    .disabled(voice.phase != .idle)
                }
            }
            if pending != nil {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(cancelling ? "Cancelling…" : "Waiting for \(provider)…")
                    Button("Cancel request", action: cancelWork)
                        .disabled(cancelling)
                }
            }
            if preview == nil && !voice.conversing {
                if store.workspace.sales != nil {
                    Button(store.workspace.sales?.pack != nil ? "Sales Assistant" : "Sales records") { showingSales = true }
                        .disabled(!canOpenPack)
                }
                Button("Specialists", systemImage: "person.2", action: { showRoles(nil) })
                    .keyboardShortcut("j")
                    .disabled(!canOpenPack)
                HStack {
                    if live {
                        Button("Preview Daily Planner", action: openPreview)
                            .disabled(pending != nil)
                    } else {
                        Button(Sample.request, systemImage: "calendar") {
                            request = Sample.request
                            ask()
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Color.sky)
                    }
                }
                HStack {
                    Button("Pack library", systemImage: "shippingbox", action: openLibrary)
                        .disabled(!canOpenPack)
                    Spacer()
                    Button("Import file…") { voicePicker = false; choosingPack = true }
                        .keyboardShortcut("o")
                        .disabled(!canOpenPack)
                }
            }
        }
    }

    private func plannerPreview(_ stage: PlannerPreview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(stage.fromLibrary ? "Pack library" : "Daily Planner")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if let pack = stage.pack {
                Label("Focus Blocks · v\(pack.version)", systemImage: "shippingbox.fill").foregroundStyle(Color.sky)
                if stage.fromLibrary {
                    if store.workspace.sales?.pack != nil {
                        Button("Sales Assistant · Installed") {
                            cancelPreview()
                            showingSales = true
                        }
                    }
                    Text(pack == store.workspace.focusPack ? "Installed · Daily Planner" : "Included with AxisZero · Daily Planner")
                }
                if let summary = stage.packSummary(in: store.workspace) { Text(summary) }
                Text("Try a free sample on this Mac. No new access.")
                if paused { Text("Your planner will stay paused.") }
            }
            if !live {
                Text("The sample uses fictional tasks. In My tasks, the planner uses saved tasks, hours and busy times you share. Hiring grants no calendar, mail or file access. Nothing is booked or sent.")
            } else {
                Text("Draft plan sends your text and any focus length to \(connections.mode.recipient). Usage limits and costs apply. The sample runs locally.")
            }
            if live { Text("Live drafts have no access to your calendars, mail or files.") }
            if stage.verified {
                Text("Sample passed · 10:00 AM when 9:30 is busy.").foregroundStyle(Color.sky)
                Text("\(stage.pack?.minutes ?? store.workspace.sampleSchedule.duration) minutes for the quote. Nothing booked.")
            }
            HStack {
                Button(plannerInstalled || stage.pack != nil ? "Cancel" : "Decline", action: cancelPreview)
                .keyboardShortcut(.cancelAction)
                Spacer()
                if !stage.verified {
                    Button("Try sample") {
                        let guided = voice.guidingPack
                        let result = trySample(stage)
                        if guided { voice.speak(result.sampleResult(in: store.workspace), awaitingApproval: result.verified) }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                } else {
                    Button(stage.approvalTitle(in: store.workspace)) { approve(stage) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .controlSize(.large)
        }
        .foregroundStyle(Color.mist)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.iris.opacity(0.13), in: .rect(cornerRadius: 12))
    }

    private var plannerControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Label(paused ? "Daily Planner paused" : "Daily Planner installed", systemImage: "checkmark.circle")
                .foregroundStyle(Color.sky)
            if let pack = store.workspace.focusPack {
                HStack {
                    Text("Focus Blocks v\(pack.version) · \(pack.minutes) min")
                    Spacer()
                    Button("Remove pack") { removingPack = true }
                        .disabled(pending != nil)
                        .confirmationDialog("Remove Focus Blocks?", isPresented: $removingPack, titleVisibility: .visible) {
                            Button("Remove Focus Blocks", role: .destructive) {
                                guard let next = HiringDecision.removePack.applying(to: store.workspace),
                                      store.save(next) else { return }
                                voice.stop()
                                draft = nil
                                spokenReply = nil
                                notice = "Focus Blocks removed. Daily Planner kept."
                            }
                        } message: {
                            Text("Restore the 30-minute sample, clear the draft and keep your planner and original file.")
                        }
                }
            }
            if live && canDraft {
                Button("Draft with Brain notes…") { sharing = true }
                    .disabled(!canSubmit || voice.phase != .idle)
            }
            HStack {
                Button(!live ? "Run sample" : "Draft plan") { runPlanner() }
                    .keyboardShortcut(live ? nil : KeyboardShortcut("r", modifiers: [.command, .shift]))
                    .disabled(!canDraft || pending != nil || preview != nil || (live && !canSubmit))
                Button(paused ? "Resume" : "Pause") {
                    cancelWork()
                    var next = store.workspace
                    next.plannerPaused = paused ? nil : true
                    if store.save(next) {
                        notice = nil
                        spokenReply = nil
                    }
                }
                Button("Undo hire") { confirmingRemoval = true }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                    .disabled(preview != nil)
                    .confirmationDialog("Remove Daily Planner?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                        Button("Remove Daily Planner", role: .destructive, action: removePlanner)
                    } message: {
                        Text(store.workspace.focusPack == nil
                             ? "Removes the planner and its draft. Your tasks stay on this Mac."
                             : "Removes the planner, its pack settings and its draft. Keeps your tasks and the original pack file.")
                    }
            }
        }
    }

    private var canOpenPack: Bool {
        preview == nil && pending == nil && !voice.conversing && voice.phase == .idle &&
            !connections.presented && !store.settingUp
    }

    private func openLibrary() {
        spokenReply = nil
        do {
            let url = Bundle.main.url(forResource: "Focus Blocks", withExtension: "json")
            preview = try PlannerPreview(libraryURL: url, in: store.workspace)
            notice = nil
        } catch {
            notice = "The pack library couldn’t open. Try reinstalling AxisZero or choose Import file. Nothing changed."
        }
    }

    private func reviewPack(_ url: URL, guided: Bool = false) {
        guard canOpenPack, url.isFileURL else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try FocusPack.readData(url, limit: 65_536)
            if let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               fields["id"] as? String == "sales-assistant" {
                let offer = try SalesPack.read(data)
                if let installed = store.workspace.sales?.pack {
                    guard installed == offer else {
                        notice = "A different Sales Assistant is installed. Export your records and remove it before replacing it."
                        return
                    }
                    showingSales = true
                } else {
                    voicePicker = guided
                    salesOffer = offer
                }
                notice = nil
                return
            }
            let pack = try FocusPack.decode(data)
            guard pack.canReplace(store.workspace.focusPack) else {
                notice = "Choose a newer version or remove the current pack first. Nothing changed."
                return
            }
            let stage = PlannerPreview(pack: pack)
            preview = stage
            notice = nil
            spokenReply = nil
            if guided { guidePack(stage) }
        } catch {
            notice = (error as? LocalizedError)?.errorDescription ?? "Couldn’t read this pack. Choose a local copy."
        }
    }

    private func cancelPreview() {
        cancelWork()
        preview = nil
        notice = nil
        requestFocused = true
    }

    private func trySample(_ stage: PlannerPreview) -> PlannerPreview {
        let result = stage.verify()
        preview = result
        notice = result.verified ? nil : PlannerPreview.failedSample
        return result
    }

    private func guidePack(_ stage: PlannerPreview) {
        guard preview == stage, let intro = stage.introduction(in: store.workspace) else { return }
        voice.converse(packIntroduction: intro) { command in
            guard preview == stage else { throw CancellationError() }
            return try packReply(command, stage: stage)
        }
    }

    private func packReply(_ command: String, stage: PlannerPreview) throws -> (reply: String, pause: Bool) {
        guard let intro = stage.introduction(in: store.workspace) else { throw CancellationError() }
        missedCommand = nil
        switch PackCommand(command) {
        case .trySample:
            let result = trySample(stage)
            guard result.verified else {
                voice.speak(PlannerPreview.failedSample)
                throw CancellationError()
            }
            return (result.sampleResult(in: store.workspace), true)
        case .cancel:
            cancelPreview()
            notice = "Cancelled. Nothing changed."
            throw CancellationError()
        case .repeatGuide: return (intro, false)
        case .unknown:
            missedCommand = String(command.prefix(60))
            return ("I missed that. Say Try sample or Cancel, or use the buttons on screen.", false)
        }
    }

    private func importPack() {
        voicePicker = voice.conversing
        voice.stop()
        request = ""
        choosingPack = true
    }

    private func openRoutine(_ routine: DailyRoutine) {
        voice.stop()
        request = ""
        spokenReply = nil
        guard store.workspace.showingTasks else {
            notice = "Choose My tasks to open your personal briefing or review. The example stays separate."
            return
        }
        notice = nil
        store.routine = routine
    }

    private func showRoles(_ role: Specialist?) {
        presentRole(SpecialistPreview(role: role ?? .planner))
    }

    private func presentRole(_ selection: SpecialistPreview) {
        voice.stop()
        notice = nil
        spokenReply = nil
        rolePreview = selection
    }

    private func routeRole(_ message: String) -> Bool {
        let command = message.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if ["sales assistant", "open sales assistant", "which proposals need a follow-up",
            "which proposals need a follow up", "which proposals need a followup"].contains(command) {
            voice.stop()
            request = ""
            if store.workspace.sales != nil { showingSales = true }
            else { notice = "Choose Import file and open your separate Sales Assistant JSON pack." }
            return true
        }
        if command.hasPrefix("remind me ") || ["reminders", "open reminders", "set a reminder"].contains(command) {
            voice.stop()
            request = ""
            guard store.workspace.showingTasks else {
                notice = "Switch to My tasks to set a reminder."
                return true
            }
            store.routineRequest = command
            store.editingRoutine = true
            return true
        }
        guard let role = Specialist(request: message) else { return false }
        request = ""
        showRoles(role)
        return true
    }

    private func routeLocal(_ text: String) -> Bool {
        guard let command = LocalCommand(text) else { return false }
        voice.stop()
        request = ""
        spokenReply = nil
        notice = nil
        store.localCommand = command
        return true
    }

    private func ask() {
        guard canSubmit else { return }
        let message = submission
        if routeLocal(message) || routeRole(message) { return }
        if let routine = DailyRoutine(request: message) { openRoutine(routine); return }
        let command = SampleHiringReply(request: message)
        if command == .packLibrary {
            voice.stop()
            request = ""
            openLibrary()
            return
        }
        if command == .importPack { importPack(); return }
        if live {
            let input = interview.input(for: message)
            start(instructions: HiringInterview.instructions, input: input) { reply in
                record(message, reply: reply)
            }
        } else {
            request = ""
            if command == .dailyPlanner {
                preview = PlannerPreview.guide.verify()
                notice = preview?.verified == true ? nil : "Sample check failed. Daily Planner cannot be added."
            } else {
                notice = "Choose Specialists to try a job, or ask “\(Sample.request)”."
            }
        }
    }

    private func record(_ message: String, reply: String) {
        interview.record(request: message, reply: reply)
        request = ""
        if SampleHiringReply(request: message) == .dailyPlanner { preview = .guide }
        spokenReply = reply
    }

    private func startConversation() {
        guard live || voice.isStandard, request.isEmpty, pending == nil, preview == nil, !connections.presented else { return }
        notice = nil
        voice.converse { question in
            if voice.guidingPack {
                guard let preview else { throw CancellationError() }
                return try packReply(question, stage: preview)
            }
            if routeLocal(question) { throw CancellationError() }
            if let selection = try VoiceSession.specialistPreview(question) {
                request = ""
                presentRole(selection)
                throw CancellationError()
            }
            if routeRole(question) { throw CancellationError() }
            if let routine = DailyRoutine(request: question) {
                openRoutine(routine)
                throw CancellationError()
            }
            switch SampleHiringReply(request: question) {
            case .packLibrary:
                openLibrary()
                guard let intro = preview?.introduction(in: store.workspace) else {
                    return (notice ?? "Library unavailable.", true)
                }
                voice.enterPackGuide()
                return ((store.workspace.sales?.pack == nil ? "" : "Sales Assistant is installed. ") + intro, false)
            case .importPack:
                importPack()
                throw CancellationError()
            default: break
            }
            request = question
            spokenReply = nil
            if voice.isStandard || !live {
                voice.stop()
                notice = live ? "Kept on this Mac. Review the text before choosing Ask to send it to \(connections.mode.recipient)." : "Choose What can I do? to see local commands. Nothing was sent."
                throw CancellationError()
            }
            let instructions = HiringInterview.instructions + " Speak naturally. Keep your reply to one or two short sentences."
            let reply: String
            do {
                reply = try await response(instructions, input: interview.input(for: question))
            } catch {
                throw ConnectionFailure((error as? LocalizedError)?.errorDescription ?? "Agent HR couldn’t reply. Conversation ended.")
            }
            try Task.checkCancellation()
            guard voice.conversing else { throw CancellationError() }
            record(question, reply: reply)
            return (reply, preview != nil)
        }
    }

    private func openPreview() {
        guard pending == nil, preview == nil else { return }
        voice.stop()
        preview = .guide
        notice = nil
    }

    private func approve(_ stage: PlannerPreview) {
        guard pending == nil, preview == stage, stage.verified else { return }
        let announce = stage.pack != nil && voice.guidingPack
        voice.stop()
        let reused = plannerInstalled
        let changedPack = stage.pack != nil && stage.pack != store.workspace.focusPack
        if let next = HiringDecision.approve(stage).applying(to: store.workspace), !store.save(next) { return }
        preview = nil
        if changedPack { draft = nil }
        let confirmation = changedPack ? "Focus Blocks installed. " + (paused ? "Daily Planner remains paused." : "Daily Planner is ready.")
            : paused ? "Already hired. Choose Resume to run Daily Planner."
            : reused ? "Daily Planner reused." : "Daily Planner hired."
        notice = confirmation
        spokenReply = confirmation
        if announce { voice.speak(confirmation) }
    }

    private func runPlanner(reviewed: BrainSelection? = nil) {
        guard canDraft, pending == nil, preview == nil else { return }
        if live {
            guard canSubmit else { return }
            start(instructions: HiringInterview.draftInstructions(for: store.workspace), input: submission, reviewed: reviewed) { reply in
                guard canDraft else { return }
                draft = reply
                spokenReply = reply
            }
        } else {
            let schedule = store.workspace.sampleSchedule
            let reply = suggestedStart(in: schedule).map {
                "\(clock($0)) · Spend \(schedule.duration) minutes on the quote."
            } ?? "No open slot before the deadline."
            draft = reply
        }
    }

    private func response(_ instructions: String, input: String, reviewed: BrainSelection? = nil) async throws -> String {
        let output = try await connections.respond(instructions, input, reviewed: reviewed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !output.isEmpty else { throw ConnectionFailure("The model returned an empty reply. Try again.") }
        return HiringInterview.bounded(output)
    }

    private func start(instructions: String, input: String, reviewed: BrainSelection? = nil, receive: @escaping (String) -> Void) {
        guard pending == nil else { return }
        voice.stop()
        notice = nil
        spokenReply = nil
        pending = Task {
            defer {
                pending = nil
                cancelling = false
            }
            guard !Task.isCancelled else { return }
            do {
                let output = try await response(instructions, input: input, reviewed: reviewed)
                try Task.checkCancellation()
                receive(output)
            } catch {
                guard !Task.isCancelled else { return }
                notice = (error as? LocalizedError)?.errorDescription ?? "The request failed. Try again."
            }
        }
    }

    private func cancelWork() {
        if let pending {
            cancelling = true
            pending.cancel()
        }
        voice.stop()
    }

    private func removePlanner() {
        cancelWork()
        guard let next = HiringDecision.undo.applying(to: store.workspace), store.save(next) else { return }
        draft = nil
        spokenReply = nil
        notice = "Daily Planner removed."
    }
}
