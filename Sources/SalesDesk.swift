import SwiftUI
import UniformTypeIdentifiers

/// Local sales records and editable drafts. Nothing here reads an inbox or sends a message.
struct SalesDesk: View {
    let store: Store
    @Environment(\.dismiss) private var dismiss
    @LocalState private var selection: String?
    @LocalState private var editing: LeadDraft?
    @LocalState private var importing = false
    @LocalState private var preview: ImportBatch?
    @LocalState private var edits: [String: String] = [:]
    @LocalState private var approved: [String: String] = [:]
    @LocalState private var undo: [Lead]?
    @LocalState private var removing = false
    @LocalState private var deleting = false
    @LocalState private var message: String?

    private var state: SalesState? { store.workspace.sales }
    private var leads: [Lead] { state?.leads ?? [] }
    private var installed: Bool { state?.pack != nil }
    private var paused: Bool { state?.paused == true }
    private static let groups = [("draft", "Ready to draft"), ("introduce", "Introduce"), ("check", "Check first"), ("skip", "Leave for now")]

    private func decision(_ lead: Lead) -> SalesDecision? {
        guard !paused, let pack = state?.pack else { return nil }
        return pack.evaluate(lead, on: Date(), waitDays: state?.waitDays ?? pack.waitDays)
    }

    var body: some View {
        let decisions = Dictionary(leads.map { ($0.id, decision($0)) }, uniquingKeysWith: { first, _ in first })
        return VStack(alignment: .leading, spacing: 0) {
            header.padding(16)
            Divider()
            controls(decisions).padding(.horizontal, 16).padding(.vertical, 8)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                list(decisions).frame(width: 240)
                Divider()
                detail(decisions).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let message {
                Divider()
                Text(message).foregroundStyle(Color.sky).padding(.horizontal, 16).padding(.vertical, 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 720, height: 470)
        .font(.callout)
        .foregroundStyle(.white)
        .tint(.iris)
        .background(Color(red: 0.065, green: 0.075, blue: 0.17))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error) where (error as? CocoaError)?.code == .userCancelled: break
            case .failure: show("Couldn’t open the file. Choose a local CSV.")
            }
        }
        .sheet(item: $editing) { item in
            LeadEditor(item: item, voice: store.connections.voice, commit: commit)
        }
        .sheet(item: $preview) { batch in
            ImportPreview(batch: batch, existing: Set(leads.map(\.id)), add: add)
        }
        .onDisappear { store.connections.voice.stop() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(installed ? paused ? "Sales Assistant · Paused" : "Sales Assistant" : "Saved records").eyebrow()
                Text("Sales desk").font(.system(size: 24, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text("Records stay on this Mac. No inbox access. Nothing is sent for you.")
                    .foregroundStyle(Color.mist)
            }
            Spacer()
            Button("Add", systemImage: "plus") { editing = LeadDraft(lead: Lead(id: UUID().uuidString.prefix(8).lowercased()), isNew: true) }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!installed)
            Button("Import…") { importing = true }.disabled(!installed)
            Button("Export…", action: export).disabled(leads.isEmpty)
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }

    private func controls(_ decisions: [String: SalesDecision?]) -> some View {
        HStack(spacing: 10) {
            if let pack = state?.pack {
                let days = state?.waitDays ?? pack.waitDays
                Stepper("Follow up after \(days) days", value: Binding(get: { days }, set: { setWait($0) }), in: 1...365)
                    .fixedSize()
                if state?.waitDays != nil {
                    Button("Use \(pack.waitDays)") { setWait(nil) }
                        .accessibilityLabel("Use the pack default of \(pack.waitDays) days")
                }
                Button(paused ? "Resume" : "Pause") {
                    store.connections.voice.stop()
                    change(paused ? "Resumed." : "Paused. Records are kept.") { $0.paused.toggle() }
                }
            }
            if let undo {
                Button("Undo") {
                    if saveLeads(undo, done: "Last record change undone.") { self.undo = nil }
                }
                .accessibilityHint("Restores records as they were before the last change")
            }
            Spacer()
            if installed && !paused && store.connections.voice.enabled {
                DailyVoiceControls(voice: store.connections.voice, summary: counts(decisions))
            }
            if installed {
                Button("Remove assistant…") { removing = true }
                    .confirmationDialog("Remove Sales Assistant?", isPresented: $removing, titleVisibility: .visible) {
                        Button("Remove Sales Assistant", role: .destructive) {
                            store.connections.voice.stop()
                            change("Assistant removed. Records and tasks are kept.") {
                                $0.pack = nil
                                $0.paused = false
                            }
                        }
                    } message: {
                        Text("Your records and follow-up tasks stay. You can still export or delete records.")
                    }
            }
            if !leads.isEmpty {
                Button("Delete records…", role: .destructive) { deleting = true }
                    .confirmationDialog("Delete all \(leads.count) records?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete all records", role: .destructive) {
                            if saveLeads([], done: "Records deleted. Follow-up tasks are kept.") { undo = nil }
                        }
                    } message: {
                        Text("This can’t be undone. Export first if you may need them. Follow-up tasks are kept.")
                    }
            }
        }
        .controlSize(.small)
    }

    private func counts(_ decisions: [String: SalesDecision?]) -> String {
        let groups = Self.groups.map { group, title in
            "\(decisions.values.filter { $0?.group == group }.count) \(title.lowercased())"
        }
        return "\(leads.count) sales records: \(groups.joined(separator: ", "))."
    }

    private func list(_ decisions: [String: SalesDecision?]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if leads.isEmpty {
                    Text(installed ? "No records yet. Add one or import a CSV." : "No records. Install Sales Assistant from Agent HR.")
                        .foregroundStyle(Color.mist)
                }
                if paused || !installed {
                    ForEach(leads) { row($0) }
                } else {
                    ForEach(Self.groups, id: \.0) { group, title in
                        let members = leads.filter { decisions[$0.id]??.group == group }
                        if !members.isEmpty {
                            Text("\(title) · \(members.count)").eyebrow().padding(.top, 4)
                            ForEach(members) { row($0) }
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private func row(_ lead: Lead) -> some View {
        let selected = lead.id == selection
        let name = lead.client.isEmpty ? "No client name" : lead.client
        return Button { selection = lead.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: name).fontWeight(.medium).lineLimit(1)
                Text(verbatim: lead.project.isEmpty ? lead.stage : "\(lead.project) · \(lead.stage)")
                    .font(.caption).foregroundStyle(Color.mist).lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.iris.opacity(0.36) : .white.opacity(0.045), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func detail(_ decisions: [String: SalesDecision?]) -> some View {
        if let lead = leads.first(where: { $0.id == selection }) {
            let decision = decisions[lead.id] ?? nil
            SalesRecordDetail(store: store, lead: lead, decision: decision,
                              text: Binding(get: { edits[lead.id] ?? decision?.draft ?? "" }, set: { edits[lead.id] = $0 }),
                              approved: Binding(get: { approved[lead.id] }, set: { approved[lead.id] = $0 }),
                              edit: { editing = LeadDraft(lead: lead, isNew: false) },
                              remove: {
                                  if saveLeads(leads.filter { $0.id != lead.id }, done: "Record removed. Choose Undo to restore it.") {
                                      selection = nil
                                  }
                              })
                .id(lead.id)
        } else {
            Text("Choose a record.").foregroundStyle(Color.mist).padding(16)
        }
    }

    private func show(_ text: String) {
        message = text
        AccessibilityNotification.Announcement(text).post()
    }

    @discardableResult
    private func change(_ done: String, _ update: (inout SalesState) -> Void) -> Bool {
        var next = store.workspace
        var sales = next.sales ?? SalesState()
        update(&sales)
        next.sales = sales.pack == nil && sales.leads.isEmpty ? nil : sales
        guard store.save(next) else {
            // Reported here; the window alert would queue behind this sheet.
            store.saveFailed = false
            show("Couldn’t save. Nothing changed. Check free space and permissions, or reopen AxisZero OS.")
            return false
        }
        show(done)
        return true
    }

    private func setWait(_ days: Int?) {
        if change("Wait time saved.", { $0.waitDays = days }) { edits = [:] }
    }

    /// Every record change passes the export rules first, so saved records can always be exported.
    @discardableResult
    private func saveLeads(_ next: [Lead], done: String) -> Bool {
        do { _ = try LeadCSV.export(next) }
        catch {
            show(error.localizedDescription)
            return false
        }
        let before = leads
        guard change(done, { $0.leads = next }) else { return false }
        for old in before where !next.contains(old) { edits[old.id] = nil; approved[old.id] = nil }
        undo = before
        return true
    }

    /// Returns a problem to show in the editor, or nil when saved.
    private func commit(_ lead: Lead, isNew: Bool) -> String? {
        var next = leads
        if let index = next.firstIndex(where: { $0.id == lead.id }) {
            if isNew { return "That id is already used. Choose another." }
            next[index] = lead
        } else {
            next.append(lead)
        }
        guard saveLeads(next, done: "Record saved.") else { return message }
        selection = lead.id
        return nil
    }

    private func add(_ incoming: [Lead]) {
        let known = Set(leads.map(\.id))
        let new = incoming.filter { !known.contains($0.id) }
        saveLeads(leads + new, done: "Added \(new.count) \(new.count == 1 ? "record" : "records"). Existing records were not changed.")
    }

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            preview = ImportBatch(leads: try LeadCSV.parse(FocusPack.readData(url, limit: LeadCSV.byteLimit)))
        } catch {
            show((error as? LocalizedError)?.errorDescription ?? "Couldn’t read this file. Choose a local CSV.")
        }
    }

    private func export() {
        do {
            let data = try LeadCSV.export(leads)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.nameFieldStringValue = "Sales records.csv"
            panel.message = "The file holds your sales records as plain text."
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            show(leads.count == 1 ? "Exported 1 record." : "Exported \(leads.count) records.")
        } catch {
            show((error as? LocalizedError)?.errorDescription ?? "Couldn’t export. Choose another location.")
        }
    }
}

private struct SalesRecordDetail: View {
    let store: Store
    let lead: Lead
    let decision: SalesDecision?
    @Binding var text: String
    @Binding var approved: String?
    let edit: () -> Void
    let remove: () -> Void
    @LocalState private var date = Date()
    @LocalState private var addingTask = false
    @LocalState private var review: (text: String, api: ModelAPI, session: UUID)?
    @LocalState private var rewrite: Task<Void, Never>?
    @LocalState private var previous: String?
    @LocalState private var message: String?

    private var connections: Connections { store.connections }

    private var taskTitle: String {
        let suffix = " (\(lead.id.prefix(40)))"
        let name = [lead.client, lead.project].filter { !$0.isEmpty }.joined(separator: " · ")
        let title = "Follow up: \(name)".split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(title.prefix(160 - suffix.count)) + suffix
    }
    private var hasTask: Bool {
        store.workspace.hasOpenFollowUp(for: lead)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: lead.client.isEmpty ? "No client name" : lead.client)
                    .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                field("Project", lead.project)
                field("Stage", lead.stage)
                field("Sent", lead.sent)
                field("Last contact", lead.lastContact)
                field("Next step", lead.nextStep)
                HStack {
                    Button("Edit…", action: edit)
                    Button("Remove record", role: .destructive, action: remove)
                }
                if let decision {
                    Divider()
                    Text(verbatim: decision.reason).foregroundStyle(Color.sky)
                    if decision.draft != nil { draftEditor }
                    followUp
                }
                if let message { Text(message).foregroundStyle(Color.sky) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        // Pausing or removing the assistant ends a rewrite in flight.
        .onChange(of: decision == nil) { rewrite?.cancel() }
        .onDisappear {
            rewrite?.cancel()
            connections.voice.stop()
        }
    }

    private var draftEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Draft · not sent").eyebrow()
            TextEditor(text: $text)
                .font(.callout).frame(height: 100)
                .scrollContentBackground(.hidden)
                .padding(6).background(.white.opacity(0.08), in: .rect(cornerRadius: 8))
                .accessibilityLabel("Editable draft")
                .disabled(rewrite != nil)
            GuidedDictation(voice: connections.voice, label: "addition") { text = VoiceAPI.appending($0, to: text) }
                .disabled(rewrite != nil || review != nil)
            HStack {
                Button("Copy draft") {
                    NSPasteboard.general.clearContents()
                    message = NSPasteboard.general.setString(text, forType: .string)
                        ? "Copied. Record the contact date yourself after you send it." : "Couldn’t copy the draft."
                }
                .disabled(text.isEmpty)
                if let previous, rewrite == nil {
                    Button("Undo rewrite") {
                        text = previous
                        self.previous = nil
                    }
                }
                if let api = connections.mode.salesRewriteAPI {
                    if rewrite != nil {
                        ProgressView().controlSize(.small)
                        Button("Cancel rewrite") { rewrite?.cancel() }
                    } else {
                        Button("Rewrite…") { review = (text, api, connections.conversation) }
                            .disabled(text.isEmpty || text.utf8.count > HiringInterview.textLimit || connections.voice.phase != .idle)
                            .confirmationDialog("Send this draft to \(review?.api.name ?? "")?",
                                                isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } }),
                                                titleVisibility: .visible, presenting: review) { snapshot in
                                Button("Send draft for rewrite") { send(snapshot.text, to: snapshot.api, session: snapshot.session) }
                            } message: { snapshot in
                                Text(verbatim: "Only the draft text shown is sent, with a rewrite instruction. Check it for private details. Usage limits and costs apply.\n\n\(snapshot.text)")
                            }
                    }
                }
            }
            if connections.mode.salesRewriteAPI == nil {
                Text("Edit and copy locally. AI rewrites require your own API key and may incur charges.").foregroundStyle(Color.mist)
            } else if text.utf8.count > HiringInterview.textLimit {
                Text("Shorten the draft to \(HiringInterview.textLimit) bytes to rewrite it.").foregroundStyle(Color.mist)
            }
            if connections.voice.enabled && !text.isEmpty {
                if approved == text {
                    DailyVoiceControls(voice: connections.voice, summary: text)
                } else {
                    Button("Approve draft for read-aloud") { approved = text }
                }
            }
        }
    }

    private var followUp: some View {
        HStack {
            DatePicker("Follow-up date", selection: $date, displayedComponents: .date).fixedSize()
            Button(hasTask ? "Task already open" : "Add task…") { addingTask = true }
                .disabled(hasTask)
                .confirmationDialog("Add this follow-up task?", isPresented: $addingTask, titleVisibility: .visible) {
                    Button("Add task", action: addTask)
                } message: {
                    Text("\(taskTitle)\n\(date.formatted(date: .abbreviated, time: .omitted)). Saved on this Mac in My tasks.")
                }
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Color.mist).frame(width: 90, alignment: .leading)
            Text(verbatim: value.isEmpty ? "Not recorded" : value).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func addTask() {
        guard !hasTask else { return }
        var next = store.workspace
        // Adding a task must not switch the Today view away from the example.
        var day = next.personal ?? PersonalDay(showingTasks: false)
        day.tasks.append(DayTask(title: taskTitle, planned: TaskDay(date), due: TaskDay(date), salesLeadID: lead.id))
        next.personal = day
        if store.save(next) {
            message = "Task added."
        } else {
            store.saveFailed = false
            message = "Couldn’t save the task. Nothing changed."
        }
    }

    private func send(_ sent: String, to api: ModelAPI, session: UUID) {
        guard rewrite == nil, !sent.isEmpty, sent.utf8.count <= HiringInterview.textLimit,
              sent == text, connections.voice.phase == .idle else { return }
        connections.voice.stop()
        message = nil
        rewrite = Task {
            defer { rewrite = nil }
            guard connections.mode.salesRewriteAPI == api, connections.conversation == session else {
                message = "Connection changed. Review the draft again."
                return
            }
            do {
                let output = try await connections.respond(
                    "Rewrite this message so it is clear, friendly and brief. Keep every fact. Add no facts, names or promises. Return only the message.",
                    sent).trimmingCharacters(in: .whitespacesAndNewlines)
                try Task.checkCancellation()
                guard !output.isEmpty, text == sent else { return }
                previous = sent
                text = HiringInterview.bounded(output)
                message = "Rewritten. Review it before you copy."
            } catch {
                message = Task.isCancelled ? "Rewrite cancelled." : (error as? LocalizedError)?.errorDescription ?? "Couldn’t rewrite. Your draft is unchanged."
            }
        }
    }
}

private struct LeadDraft: Identifiable {
    let id = UUID()
    var lead: Lead
    let isNew: Bool
}

private struct LeadEditor: View {
    @LocalState private var item: LeadDraft
    let voice: AxisZeroVoice
    let commit: (Lead, Bool) -> String?
    @Environment(\.dismiss) private var dismiss
    @LocalState private var problem: String?

    init(item: LeadDraft, voice: AxisZeroVoice, commit: @escaping (Lead, Bool) -> String?) {
        _item = LocalState(initialValue: item)
        self.voice = voice
        self.commit = commit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.isNew ? "New record" : "Edit record").font(.headline).accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                row("ID", $item.lead.id, locked: !item.isNew)
                row("Client", $item.lead.client)
                row("Project", $item.lead.project)
                GridRow {
                    Text("Stage")
                    Picker("Stage", selection: $item.lead.stage) {
                        ForEach(Lead.stages, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
                row("Sent", $item.lead.sent, prompt: "YYYY-MM-DD or empty")
                row("Last contact", $item.lead.lastContact, prompt: "YYYY-MM-DD or empty")
                row("Next step", $item.lead.nextStep)
            }
            .textFieldStyle(.roundedBorder)
            GuidedDictation(voice: voice, label: "next step") {
                item.lead.nextStep = VoiceAPI.appending($0, to: item.lead.nextStep)
            }
            if let problem { Text(problem).foregroundStyle(.orange) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") {
                    problem = commit(item.lead, item.isNew)
                    if problem == nil { dismiss() }
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onDisappear { voice.stop() }
    }

    private func row(_ label: String, _ text: Binding<String>, prompt: String = "", locked: Bool = false) -> some View {
        GridRow {
            Text(label).accessibilityHidden(true)
            TextField(label, text: text, prompt: Text(prompt)).labelsHidden()
                .accessibilityLabel(label).disabled(locked)
        }
    }
}

private struct ImportBatch: Identifiable {
    let id = UUID()
    let leads: [Lead]
}

private struct ImportPreview: View {
    let batch: ImportBatch
    let existing: Set<String>
    let add: ([Lead]) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let new = batch.leads.filter { !existing.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 10) {
            Text("Review import").font(.headline).accessibilityAddTraits(.isHeader)
            Text("New records: \(new). Already saved: \(batch.leads.count - new). Existing records stay unchanged.")
                .foregroundStyle(Color.mist)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(batch.leads) { lead in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(existing.contains(lead.id) ? "Skipped" : "New") · id \(lead.id)").fontWeight(.medium)
                            Text(verbatim: "client: \(lead.client) · project: \(lead.project) · stage: \(lead.stage)")
                            Text(verbatim: "sent: \(lead.sent) · lastContact: \(lead.lastContact) · nextStep: \(lead.nextStep)")
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(new == 1 ? "Add 1 record" : "Add \(new) records") {
                    add(batch.leads)
                    dismiss()
                }
                .buttonStyle(.borderedProminent).disabled(new == 0)
            }
        }
        .font(.callout)
        .padding(20)
        .frame(width: 600, height: 400)
    }
}
