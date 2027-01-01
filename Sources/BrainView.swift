import SwiftUI
import UniformTypeIdentifiers

struct BrainView: View {
    let store: Store
    let command: LocalCommand
    @Environment(\.dismiss) private var dismiss
    @LocalState private var query = ""
    @LocalState private var category: BrainCategory?
    @LocalState private var notes: [BrainNote] = []
    @LocalState private var preferences = false
    @LocalState private var editing = false
    @LocalState private var original: BrainNote?
    @LocalState private var title = ""
    @LocalState private var content = ""
    @LocalState private var kind = BrainCategory.knowledge
    @LocalState private var importedDate: Date?
    @LocalState private var problem: String?
    @LocalState private var notesUnavailable = false
    @LocalState private var notice: String?
    @LocalState private var deleting = false
    @LocalState private var clearing = false
    @LocalState private var restore: (backup: BrainSnapshot, previous: BrainSnapshot)?
    @LocalState private var started = false
    private var voice: AxisZeroVoice { store.connections.voice }
    private var brain: BrainStore { store.brain }

    var body: some View {
        EditorSheet(heading: editing ? "Review note" : "AxisZero Brain", problem: problem, failed: false) {
            if editing, let notice { Text(verbatim: notice).foregroundStyle(Color.sky) }
            if let restore {
                Text("Restore this workspace?").font(.headline)
                Text(verbatim: restore.backup.summary)
                Text("This replaces the current workspace, including tasks, notes, hires, settings and sales records. A local recovery copy of the previous data will be kept. Chat and connections close. Credentials and external calendar events stay untouched.")
                Text(verbatim: "Current · " + restore.previous.summary)
            } else if editing { editor }
            else { library }
        } actions: {
            if let restore {
                Button("Cancel") { self.restore = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Replace workspace", role: .destructive) {
                    attempt { try store.restore(restore.backup, replacing: restore.previous) }
                }
            } else if editing {
                Button("Cancel") { leaveEditor() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save note", action: save)
                    .disabled(!BrainNote.validTitle(title) || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || voice.phase != .idle)
                    .keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
            } else {
                Button("Refresh", action: refresh)
                Spacer()
                if let notice { Text(verbatim: notice).foregroundStyle(Color.sky) }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .sheet(isPresented: $preferences) {
            MemoryView(memory: proposedMemory) { memory in
                var day = store.workspace.personal ?? PersonalDay()
                day.memory = memory
                return store.savePersonal(day)
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            switch command {
            case .remember(let text): edit(text: text)
            case .search(let text), .forget(let text):
                query = text.trimmingCharacters(in: .punctuationCharacters)
                if case .forget = command { notice = "Open the note you mean, then choose Delete. Nothing has been removed." }
            default: break
            }
            refresh()
        }
        .onDisappear { voice.stop() }
    }

    private var library: some View {
        Group {
            Text("Saved on this Mac. Choose individual notes to share with a model for one request.")
                .foregroundStyle(Color.mist)
            if notesUnavailable {
                Text("Brain couldn’t load the note list. Check your files and choose Refresh, or review a backup to repair damaged data.")
                BrainRepairButton(store: store)
            }
            HStack {
                Button("What you remember") { preferences = true }
                Button("Add note") { edit() }.buttonStyle(.borderedProminent)
                Button("Import…", action: importNote)
            }
            TextField("Search notes", text: $query).onChange(of: query) { refresh() }
            Picker("Category", selection: $category) {
                Text("All").tag(nil as BrainCategory?)
                ForEach(BrainCategory.allCases) { Text($0.rawValue.capitalized).tag(Optional($0)) }
            }.onChange(of: category) { refresh() }
            if !notesUnavailable && notes.isEmpty { Text("No matching notes.").foregroundStyle(Color.mist) }
            ForEach(notes) { note in
                Button { edit(note) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: note.title).font(.headline)
                        Text("\(note.category.rawValue.capitalized) · \(note.date.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(Color.mist)
                        Text(verbatim: note.body).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                Divider()
            }
            DisclosureGroup("Backup and restore") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("A backup is a readable file containing the entire workspace, notes and any sales records. Keep it private. Choose a new filename.")
                    HStack {
                        Button("Back up…") {
                            notice = nil
                            guard let url = destination("AxisZero backup.json") else { return }
                            attempt {
                                try brain.backup(to: url)
                                notice = "Backup saved."
                                AccessibilityNotification.Announcement("Backup saved.").post()
                            }
                        }
                        Button("Restore…") { if let url = source([.json]) { review(url) } }
                        Button("Previous copy") { review(brain.recoveryCopyURL) }
                    }
                    Button("Clear all Brain notes…", role: .destructive) { clearing = true }
                        .disabled(category != nil || !query.isEmpty || notes.isEmpty)
                        .alert("Delete all \(notes.count) Brain notes?", isPresented: $clearing) {
                            Button("Delete notes", role: .destructive) {
                                attempt { try brain.clear(replacing: notes); refresh() }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: { Text("Preferences and tasks stay. Existing backups and exports remain. This cannot be undone.") }
                }
            }
        }
    }

    private var editor: some View {
        Group {
            TextField("Note title", text: $title)
            Picker("Category", selection: $kind) {
                ForEach(BrainCategory.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
            Text("Markdown · Stored on your Mac").foregroundStyle(Color.mist)
            TextEditor(text: $content).frame(minHeight: 115).accessibilityLabel("Note body")
            if proposedFocus != nil {
                Text("A note won’t change your schedule. You can also review your planner preference.")
                Button("Review focus preference…") { preferences = true }.disabled(voice.phase != .idle)
            }
            if voice.enabled {
                GuidedDictation(voice: voice, label: "note") { content = VoiceAPI.appending($0, to: content) }
            }
            if let original {
                Text("Created \(original.date.formatted()). Export uses the saved version.")
                HStack {
                    Button("Export Markdown…") {
                        guard let url = destination("Note.md") else { return }
                        attempt { try brain.export(original, to: url); notice = "Note exported." }
                    }
                    Button("Delete…", role: .destructive) { deleting = true }
                        .alert("Delete this saved note?", isPresented: $deleting) {
                            Button("Delete note", role: .destructive) {
                                attempt { try brain.delete(original); leaveEditor() }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: { Text("Backups, exports and previously shared copies remain.") }
                }.disabled(voice.phase != .idle)
            }
        }
    }

    private var proposedFocus: AssistantMemory.Focus? {
        guard editing else { return nil }
        let phrase = content.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return AssistantMemory.Focus.allCases.first { $0 != .anytime && phrase == "i prefer \($0.rawValue)s" }
    }

    private var proposedMemory: AssistantMemory {
        var memory = store.workspace.personal?.memory ?? AssistantMemory()
        if let proposedFocus { memory.focus = proposedFocus }
        return memory
    }

    private func attempt(_ work: () throws -> Void) {
        problem = nil
        notice = nil
        do { try work() } catch { problem = error.localizedDescription }
    }

    private func refresh() {
        do { notes = try brain.search(query, category: category); problem = nil; notesUnavailable = false }
        catch {
            notes = []
            notesUnavailable = true
            problem = error as? BrainError == .invalidNote ? "A saved Markdown note is unreadable." : error.localizedDescription
        }
    }

    private func edit(_ note: BrainNote? = nil, text: String = "") {
        original = note
        content = note?.body ?? text
        title = note?.title ?? String(text.prefix(72).prefix(while: { !$0.isNewline }))
        kind = note?.category ?? category ?? .knowledge
        importedDate = nil
        notice = nil
        editing = true
    }

    private func leaveEditor() {
        voice.stop()
        if case .remember = command { dismiss(); return }
        editing = false
        notice = nil
        refresh()
    }

    private func save() {
        attempt {
            if let original {
                _ = try brain.update(original, title: title, body: content, category: kind)
            } else {
                _ = try brain.add(title: title, body: content, category: kind, date: importedDate ?? Date())
            }
            query = ""
            category = nil
            leaveEditor()
        }
    }

    private func source(_ types: [UTType]) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func destination(_ name: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func importNote() {
        guard let url = source(["md", "markdown"].compactMap { UTType(filenameExtension: $0) }) else { return }
        attempt {
            let item = try brain.previewImport(from: url)
            edit(text: item.body)
            title = item.title
            importedDate = item.date
            kind = item.category ?? .knowledge
            notice = "Review this import. Save creates a separate copy."
        }
    }

    private func review(_ url: URL) {
        attempt { restore = try (brain.previewRestore(from: url), brain.snapshot()) }
    }
}

struct BrainRepairButton: View {
    let store: Store
    @LocalState private var preview: BrainRepairPreview?
    @LocalState private var issue: String?

    var body: some View {
        Button("Repair from backup…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do { preview = try store.brain.previewRepair(from: url) }
            catch { issue = error.localizedDescription }
        }
        .alert("Replace the entire workspace?", isPresented: Binding(get: { preview != nil },
               set: { if !$0 { preview = nil } }), presenting: preview) { review in
            Button("Replace from backup", role: .destructive) {
                do {
                    _ = try store.brain.repair(review)
                    store.reloadAfterRestore()
                } catch { issue = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { review in
            Text("Unreadable notes · \(review.unreadableNoteCount) of \(review.currentNoteCount)\n\nReplace everything with this backup?\n\(review.backup.summary)\n\nThis closes connections and keeps the original files in a readable repair copy in Application Support.")
        }
        .alert("Couldn’t repair workspace", isPresented: Binding(get: { issue != nil },
               set: { if !$0 { issue = nil } })) {
            Button("OK") { issue = nil }
        } message: { Text(issue ?? "") }
    }
}
