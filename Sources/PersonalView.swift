import SwiftUI

struct PersonalView: View {
    let day: PersonalDay
    let now: Date
    @Binding var routine: DailyRoutine?
    let voice: AxisZeroVoice
    let brain: BrainStore
    let openCommand: (LocalCommand) -> Void
    let save: (PersonalDay) -> Bool

    @LocalState private var editing: DayTask?
    @LocalState private var removed: (task: DayTask, index: Int)?
    @LocalState private var showingDone = true
    private var today: TaskDay { TaskDay(now) }

    var body: some View {
        let open = day.orderedTasks(at: now).filter { $0.completedAt == nil }
        let done = day.tasks.filter { $0.completedAt != nil }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button { editing = DayTask() } label: { Label("Add task", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("n", modifiers: .command)
                Button { openCommand(.search("")) } label: { Label("Brain", systemImage: "brain") }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Brain dump") { openCommand(.dump("")) }
            }
            #if !FIRST_USE
            QuickCaptureToggle().font(.callout)
            #endif
            HStack(spacing: 10) {
                let evening = Calendar.current.component(.hour, from: now) >= 16
                Button("Morning briefing") { routine = .morning }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .fontWeight(evening ? .regular : .semibold)
                Button("Evening review") { routine = .evening }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .fontWeight(evening ? .semibold : .regular)
            }
            if day.memory != AssistantMemory() {
                let focus = day.memory.focus == .anytime ? "Flexible focus" : "\(day.memory.focus.rawValue.capitalized) focus"
                Label("\(clock(day.memory.start)) – \(clock(day.memory.end)) · \(focus)", systemImage: "clock")
                    .foregroundStyle(Color.mist).font(.callout)
            }
            if let removed {
                HStack {
                    Text("Removed “\(removed.task.titleWithOwner)”").lineLimit(1)
                    Spacer()
                    Button("Undo", action: undo).keyboardShortcut("z", modifiers: [.command, .option])
                    Button { self.removed = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss undo")
                }
                .font(.callout)
                .padding(10)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
            }
            if open.isEmpty {
                Text(done.isEmpty ? "No tasks yet. Add the first thing on your mind." : "All open tasks are done.")
                    .foregroundStyle(Color.mist).padding(.vertical, 8)
            } else {
                Text("Open · \(open.count)").eyebrow()
                LazyVStack(spacing: 8) { ForEach(open) { row($0) } }
            }
            if !done.isEmpty {
                DisclosureGroup(isExpanded: $showingDone) {
                    LazyVStack(spacing: 8) { ForEach(done) { row($0) } }.padding(.top, 8)
                } label: {
                    Text("Done · \(done.count)").eyebrow()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(voice.phase != .idle)
        .sheet(item: $editing) { task in
            TaskEditor(task: task, isNew: !day.tasks.contains { $0.id == task.id }, voice: voice, brain: brain, existing: day.tasks, commit: commit)
        }
    }

    private func row(_ task: DayTask) -> some View {
        let isDone = task.completedAt != nil
        return HStack(alignment: .top, spacing: 10) {
            Button { toggle(task) } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18)).foregroundStyle(Color.sky).frame(width: 24, height: 24)
            }
            .accessibilityLabel(isDone ? "Reopen \(task.titleWithOwner)" : "Mark \(task.titleWithOwner) done")
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title).fontWeight(.medium).strikethrough(isDone)
                    .foregroundStyle(isDone ? Color.mist : .white).lineLimit(2).help(task.title)
                Text(details(task)).font(.caption).foregroundStyle(Color.mist)
                if !isDone && task.isOverdue(at: now) {
                    Label("Overdue", systemImage: "exclamationmark.circle").font(.caption.bold()).foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { editing = task } label: { Image(systemName: "pencil").frame(width: 24, height: 24) }
                .accessibilityLabel("Edit \(task.titleWithOwner)").help("Edit")
            Button { remove(task) } label: { Image(systemName: "trash").frame(width: 24, height: 24) }
                .accessibilityLabel("Remove \(task.titleWithOwner)").help("Remove")
        }
        .buttonStyle(.borderless)
        .padding(10)
        .background(.white.opacity(0.045), in: .rect(cornerRadius: 12))
    }

    private func details(_ task: DayTask) -> String {
        var parts = ["\(task.priority.rawValue.capitalized) priority"]
        if let owner = task.owner { parts.insert("Owner: \(owner)", at: 0) }
        if let planned = task.planned { parts.append("Planned \(label(planned))") }
        if let due = task.due { parts.append("Due \(label(due))" + (task.dueMinute.map { " at \(clock($0))" } ?? "")) }
        if let minutes = task.minutes { parts.append("\(minutes) min") }
        if task.brainNoteID != nil { parts.append("Brain note linked") }
        return parts.joined(separator: " · ")
    }

    private func label(_ value: TaskDay) -> String {
        if value == today { return "today" }
        guard let date = value.date else { return "unknown date" }
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return date.formatted(value.year == today.year ? style : style.year())
    }

    private func commit(_ task: DayTask) -> Bool {
        var next = day
        if let index = next.tasks.firstIndex(where: { $0.id == task.id }) {
            next.tasks[index] = task
        } else {
            next.tasks.append(task)
        }
        return save(next)
    }

    private func toggle(_ task: DayTask) {
        var changed = task
        changed.completedAt = task.completedAt == nil ? Date() : nil
        _ = commit(changed)
    }

    private func remove(_ task: DayTask) {
        var next = day
        guard let index = next.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        next.tasks.remove(at: index)
        // shortcut: undo keeps only the latest removal; add a stack if people remove in batches.
        if save(next) { removed = (task, index) }
    }

    private func undo() {
        guard let removed else { return }
        var next = day
        if !next.tasks.contains(where: { $0.id == removed.task.id }) {
            next.tasks.insert(removed.task, at: min(removed.index, next.tasks.count))
        }
        if save(next) { self.removed = nil }
    }
}

struct TaskOwnerField: View {
    @Binding var owner: String?

    var body: some View {
        HStack {
            Text("Owner")
            TextField("Owner", text: Binding(get: { owner ?? "" }, set: { owner = $0 }), prompt: Text("Optional"))
        }
    }
}

struct TaskMatchReview: View {
    let matches: [MeetingAction.Match]
    @Binding var kept: [MeetingAction.Match]
    let skip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(matches.indices, id: \.self) { i in
                switch matches[i] {
                case .open(let task):
                    let date = task.planned?.date?.formatted(date: .abbreviated, time: .omitted) ?? "Unplanned"
                    Text(verbatim: "Matches open task “\(task.title)” · Owner: \(task.owner ?? "Unspecified") · \(date)")
                case .selected(let number, let title, let owner):
                    Text(verbatim: "Matches task \(number) “\(title)” · Owner: \(owner ?? "Unspecified")")
                }
            }
            .foregroundStyle(.orange)
            HStack {
                Toggle(matches.count == 1 ? "Keep both" : "Keep all", isOn: Binding(
                    get: { kept == matches }, set: { kept = $0 ? matches : [] }))
                Button("Skip", action: skip)
                Text("Or edit the title.").foregroundStyle(Color.mist)
            }
        }
    }
}

struct TaskEditor: View {
    let isNew: Bool
    let voice: AxisZeroVoice
    let brain: BrainStore
    let commit: (DayTask) -> Bool
    var capture: String?
    let existing: [DayTask]

    @Environment(\.dismiss) private var dismiss
    @LocalState private var draft: DayTask
    @LocalState private var minutes: String
    @LocalState private var failed = false
    @LocalState private var keptMatches: [MeetingAction.Match] = []
    @FocusState private var titleFocused: Bool

    init(task: DayTask, isNew: Bool, voice: AxisZeroVoice, brain: BrainStore, capture: String? = nil, existing: [DayTask], commit: @escaping (DayTask) -> Bool) {
        self.brain = brain
        self.capture = capture
        self.existing = existing
        self.isNew = isNew
        self.voice = voice
        self.commit = commit
        _draft = LocalState(initialValue: task)
        _minutes = LocalState(initialValue: task.minutes.map(String.init) ?? "")
    }

    private var title: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duration: Int? { Int(minutes.trimmingCharacters(in: .whitespaces)) }

    private var problem: String? {
        if title.count > 160 { return "Keep the title to 160 characters (now \(title.count))." }
        if !DayTask.validOwner(DayTask.trimmedOwner(draft.owner)) {
            return "Use one line of up to 120 characters for the owner."
        }
        if !minutes.trimmingCharacters(in: .whitespaces).isEmpty, !(1...1440).contains(duration ?? 0) {
            return "Duration must be 1 to 1440 minutes, or empty."
        }
        return nil
    }

    var body: some View {
        let matches = isNew ? MeetingAction.matches(title, in: existing) : []
        EditorSheet(heading: isNew ? "Add task" : "Edit task", problem: problem, failed: failed) {
            if let capture {
                Text(verbatim: capture).foregroundStyle(Color.sky)
                Text("Check the planned day and deadline separately. Choose AM or PM for unclear times. Save adds one task to My tasks, without booking a calendar event.")
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Task title")
                TextField("Task title", text: $draft.title, prompt: Text("What needs doing?"))
                    .focused($titleFocused)
                if voice.enabled {
                    GuidedDictation(voice: voice, label: "title") { draft.title = $0 }
                }
            }
            TaskOwnerField(owner: $draft.owner)
            if !matches.isEmpty {
                TaskMatchReview(matches: matches, kept: $keptMatches) { dismiss() }
            }
            Picker("Priority", selection: $draft.priority) {
                ForEach(DayTask.Priority.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
            dayField("Planned day", $draft.planned)
            dayField("Due day", $draft.due)
            if draft.due != nil {
                HStack {
                    Toggle("Due time", isOn: Binding(get: { draft.dueMinute != nil },
                                                     set: { draft.dueMinute = $0 ? 720 : nil }))
                    Spacer()
                    if let minute = Binding($draft.dueMinute) {
                        timeField("Due time", minute).labelsHidden()
                    }
                }
            }
            HStack {
                Text("Estimated minutes")
                TextField("Estimated minutes", text: $minutes, prompt: Text("Optional, 1–1440"))
            }
            TaskNoteLink(brain: brain, selection: $draft.brainNoteID)
        } actions: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save") {
                var task = draft
                task.title = title
                task.owner = DayTask.trimmedOwner(draft.owner)
                task.minutes = duration
                if task.due == nil { task.dueMinute = nil }
                if commit(task) { dismiss() } else { failed = true }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(title.isEmpty || problem != nil || voice.phase != .idle || (!matches.isEmpty && keptMatches != matches))
        }
        .onAppear { titleFocused = true }
    }

    private func dayField(_ label: String, _ value: Binding<TaskDay?>) -> some View {
        HStack {
            Toggle(label, isOn: Binding(get: { value.wrappedValue != nil },
                                        set: { value.wrappedValue = $0 ? TaskDay(Date()) : nil }))
            Spacer()
            if value.wrappedValue != nil {
                DatePicker(label, selection: Binding(get: { value.wrappedValue?.date ?? Date() },
                                                     set: { value.wrappedValue = TaskDay($0) }),
                           displayedComponents: .date)
                    .labelsHidden()
            }
        }
    }
}

private struct TaskNoteLink: View {
    let brain: BrainStore
    @Binding var selection: UUID?
    @LocalState private var notes: [BrainNote] = []
    @LocalState private var search = ""
    @LocalState private var expanded = false
    @LocalState private var failed = false

    var body: some View {
        DisclosureGroup(selection == nil ? "Link a Brain note" : "Linked Brain note", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if failed {
                    Text("Couldn’t read Brain. Check your notes, then reopen this section.").foregroundStyle(.orange)
                    if selection != nil { Button("Unlink note") { selection = nil } }
                } else if notes.isEmpty && selection == nil {
                    Text("Save a decision in Brain first, then link it here.")
                } else if selection != nil {
                    Button("Unlink note") { selection = nil }
                    if let note = notes.first(where: { $0.id == selection }) {
                        Text(verbatim: note.title).font(.headline)
                        Text(verbatim: note.body).textSelection(.enabled)
                    } else {
                        Text("Note unavailable. Unlink it to choose another.")
                    }
                    Text("Only the link is saved. Linking a note never shares it with your model.").font(.callout)
                } else {
                    TextField("Find a note by title", text: $search)
                    let matches = notes.filter { search.isEmpty || $0.title.localizedStandardContains(search) }
                    if matches.isEmpty { Text("No matching titles.") }
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(matches) { note in
                            Button { selection = note.id } label: {
                                Label("\(note.title) · \(note.category.rawValue.capitalized) · \(note.date.formatted())",
                                      systemImage: "link")
                            }.buttonStyle(.link)
                        }
                    }
                }
            }.padding(.top, 6)
        }
        .onChange(of: expanded) { _, open in
            guard open else { notes = []; return }
            do { notes = try brain.notes(); failed = false }
            catch { failed = true }
        }
    }
}

/// Scrolling fields above a footer that stays visible in short windows.
struct EditorSheet<Fields: View, Actions: View>: View {
    let heading: String
    let problem: String?
    let failed: Bool
    @ViewBuilder let fields: Fields
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading).font(.system(size: 24, weight: .medium, design: .serif))
                .accessibilityAddTraits(.isHeader).padding([.horizontal, .top], 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { fields }
                    .textFieldStyle(.roundedBorder).padding(20)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                if let message = problem ?? (failed ? "Couldn’t save. Check folder permissions and free space, then retry. Your draft is still here." : nil) {
                    Text(message).font(.callout).foregroundStyle(.orange)
                }
                HStack { actions }
            }
            .padding(16)
        }
        .frame(width: 460, height: 430)
        .background(Color(red: 0.065, green: 0.075, blue: 0.17))
    }
}
