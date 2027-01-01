import Combine
import EventKit
import SwiftUI

struct MorningBriefingView: View {
    let day: PersonalDay
    let blockMinutes: Int?
    let paused: Bool
    @Binding var busy: [Range<Int>]
    let voice: AxisZeroVoice
    @LocalState private var calendars = CalendarReader()

    @Environment(\.dismiss) private var dismiss
    @LocalState private var now = Date()
    @LocalState private var busyStart = 540
    @LocalState private var busyEnd = 600
    @LocalState private var calendarPreview: CalendarBlock?
    @LocalState private var destination: String?
    @LocalState private var calendarResult: String?

    private var busyProblem: String? {
        if busyStart >= busyEnd { return "A busy period must start before it ends." }
        if busy.contains(where: { $0.lowerBound == busyStart && $0.upperBound == busyEnd }) {
            return "That busy period is already listed."
        }
        return nil
    }

    var body: some View {
        let briefing = day.briefing(at: now, busy: busy + calendars.busy, blockMinutes: blockMinutes)
        EditorSheet(heading: calendarPreview == nil ? "Morning briefing" : "Preview focus block",
                    problem: nil, failed: false) {
            if let calendarPreview {
                preview(calendarPreview)
            } else {
                briefingFields(briefing)
            }
        } actions: {
            if let calendarPreview {
                Button("Back") { self.calendarPreview = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add to Calendar") {
                    guard let destination else { return }
                    self.calendarPreview = nil
                    calendarResult = calendars.add(calendarPreview, destination: destination, personal: day,
                                                   blockMinutes: blockMinutes, manualBusy: busy)
                    refresh()
                }
                .disabled(!calendars.destinations.contains { $0.id == destination })
            } else {
                Button {
                    calendarResult = nil
                    calendars.clearAvailability(recheck: true)
                    refresh()
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command)
                Spacer()
                if voice.enabled {
                    DailyVoiceControls(voice: voice, summary: DailyRoutine.morning.summary(day: day, at: now))
                }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .id(calendarPreview != nil)
        .onAppear(perform: refresh)
        // Permission can change in System Settings without an EventKit change notification.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification).receive(on: RunLoop.main)) { _ in
            calendars.clearAvailability(recheck: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).receive(on: RunLoop.main)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
            if NSApp.isActive { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in refresh() }
    }

    @ViewBuilder private func briefingFields(_ briefing: MorningBriefing) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("As of \(now.formatted(date: .abbreviated, time: .shortened))")
            Text("My tasks · \(calendars.status)")
                .font(.callout).foregroundStyle(Color.mist)
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Suggested focus block").eyebrow()
            if let calendarResult { Text(calendarResult).font(.callout) }
            suggestion(briefing)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.iris.opacity(0.18), in: .rect(cornerRadius: 12))
        #if !FIRST_USE
        CalendarControls(reader: calendars)
        #endif

        if !briefing.overdue.isEmpty {
            Text("Overdue · \(briefing.overdue.count)").eyebrow()
            ForEach(briefing.overdue) { taskLine($0, symbol: "exclamationmark.circle") }
        }

        Text("Priorities").eyebrow()
        if briefing.priorities.isEmpty {
            Text("No open tasks for today.").foregroundStyle(Color.mist)
        }
        ForEach(briefing.priorities) { taskLine($0, symbol: "circle") }

        Text("Available today").eyebrow()
        if briefing.available.isEmpty {
            Text("No working time left today.").foregroundStyle(Color.mist)
        }
        ForEach(briefing.available, id: \.lowerBound) { Text(span($0)) }

        preferences
        busyPeriods
    }

    private func preview(_ block: CalendarBlock) -> some View {
        let date = DateFormatter()
        date.timeZone = block.timeZone
        date.dateStyle = .full
        return VStack(alignment: .leading, spacing: 8) {
            Text(block.title).font(.title3)
            Text(date.string(from: block.start))
            Text("\(span(block.minutes)) · \(block.minutes.count) minutes")
            Text("Local time zone · \(block.timeZone.identifier)")
            Picker("Destination calendar", selection: $destination) {
                Text("Choose a calendar").tag(nil as String?)
                ForEach(calendars.destinations) { choice in
                    Text(choice.label).tag(Optional(choice.id))
                }
            }
            if calendars.destinations.isEmpty {
                Text("No selected writable calendars are available.").font(.callout)
            }
        }
    }

    private func refresh() {
        now = Date()
        calendars.refresh()
    }

    @ViewBuilder private var preferences: some View {
        let memory = day.memory
        VStack(alignment: .leading, spacing: 4) {
            Text("Working hours \(span(memory.start..<memory.end))")
            Text(memory.focus == .anytime ? "Flexible focus" : "\(memory.focus.rawValue.capitalized) focus")
            if !memory.priorities.isEmpty { Text("Saved priorities · \(memory.priorities)") }
        }
        .font(.callout).foregroundStyle(Color.mist)
    }

    @ViewBuilder private var busyPeriods: some View {
        Text("Busy periods").eyebrow()
        Text("Added by you and kept only for this session.").font(.callout).foregroundStyle(Color.mist)
        ForEach(Array(busy.enumerated()), id: \.offset) { index, period in
            HStack {
                Text(span(period))
                Spacer()
                Button { busy.remove(at: index); now = Date() } label: { Image(systemName: "trash").frame(width: 24, height: 24) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove busy period \(span(period))").help("Remove")
            }
        }
        HStack {
            timeField("From", $busyStart)
            timeField("To", $busyEnd)
            Spacer()
            Button("Add") {
                guard busyProblem == nil else { return }
                busy = (busy + [busyStart..<busyEnd]).sorted { $0.lowerBound < $1.lowerBound }
                now = Date()
            }
            .disabled(busyProblem != nil)
            .accessibilityLabel("Add busy period")
        }
        if let busyProblem { Text(busyProblem).font(.callout).foregroundStyle(.orange) }
    }

    @ViewBuilder private func suggestion(_ briefing: MorningBriefing) -> some View {
        if let blockMinutes {
            if let block = briefing.block, let first = briefing.priorities.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text(span(block)).font(.title3.weight(.medium))
                    Text(first.title)
                    Text(first.minutes == block.count
                         ? "\(block.count) minutes, your estimate for this task."
                         : "\(blockMinutes) minutes from Daily Planner.")
                    Text("Based on your hours, focus preference and busy periods.")
                        .foregroundStyle(Color.mist)
                    if !calendars.destinations.isEmpty {
                        Button("Preview calendar block") {
                            let calendar = Calendar(identifier: .gregorian)
                            guard let preview = CalendarBlock(title: first.title, minutes: block, on: now, calendar: calendar),
                                  preview.isCurrent(at: Date(), calendar: calendar) else {
                                calendarResult = "This time passed or is ambiguous in your time zone. Refresh to check again."
                                refresh()
                                return
                            }
                            voice.stop()
                            calendarResult = nil
                            destination = nil
                            calendarPreview = preview
                        }
                    }
                }
                .font(.callout)
            } else {
                Text(briefing.reason ?? "Nothing to schedule.").foregroundStyle(Color.mist)
            }
        } else {
            Text(paused ? "Choose Done, then Resume in Agent HR for a suggested time."
                        : "Choose Done, then ask Agent HR to “Plan my morning” to preview Daily Planner.")
                .foregroundStyle(Color.mist)
        }
    }

    private func taskLine(_ task: DayTask, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                Text(facts(task)).font(.caption).foregroundStyle(Color.mist)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.sky)
        }
        .accessibilityElement(children: .combine)
    }
}

struct EveningReviewView: View {
    let day: PersonalDay
    let voice: AxisZeroVoice
    let save: (PersonalDay) -> Bool

    @Environment(\.dismiss) private var dismiss
    // The review is pinned to what was on screen when it opened.
    @LocalState private var base: PersonalDay
    @LocalState private var opened = Date()
    @LocalState private var now = Date()
    @LocalState private var choices: [UUID: ReviewChoice] = [:]
    @LocalState private var previewing = false
    @LocalState private var failed = false
    @LocalState private var saved = false

    init(day: PersonalDay, voice: AxisZeroVoice, save: @escaping (PersonalDay) -> Bool) {
        self.day = day
        self.voice = voice
        self.save = save
        _base = LocalState(initialValue: day)
    }

    private var stale: Bool { day != base || TaskDay(now) != TaskDay(opened) }

    var body: some View {
        let next = base.reviewing(choices, at: opened)
        let changes = zip(base.tasks, next.tasks).filter { $0 != $1 }
        EditorSheet(heading: previewing ? "Confirm changes" : "Evening review",
                    problem: stale && !saved ? "The day or your tasks changed. Close this and open the review again." : nil,
                    failed: failed) {
            if previewing {
                preview(changes)
            } else {
                review
            }
        } actions: {
            if previewing {
                Button("Back") { previewing = false; failed = false }
            } else if voice.enabled {
                DailyVoiceControls(voice: voice, summary: DailyRoutine.evening.summary(day: base, at: opened))
            }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            if previewing {
                // Command-Return, so a repeated Return cannot skip past the preview.
                Button("Confirm", action: confirm)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(changes.isEmpty || stale || saved)
            } else {
                Button("Preview changes") { voice.stop(); previewing = true }
                    .keyboardShortcut(.defaultAction)
                    .disabled(stale || changes.isEmpty)
            }
        }
        .id(previewing) // Start each step scrolled to the top.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            now = Date()
        }
    }

    @ViewBuilder private var review: some View {
        let done = base.completed(on: opened)
        let unfinished = base.unfinished(at: opened)
        Text("Done today · \(done.count)").eyebrow()
        if done.isEmpty { Text("Nothing marked done today.").foregroundStyle(Color.mist) }
        ForEach(done) { Label($0.title, systemImage: "checkmark.circle.fill") }

        Text("Unfinished · \(unfinished.count)").eyebrow()
        if unfinished.isEmpty { Text("Nothing left open for today.").foregroundStyle(Color.mist) }
        ForEach(unfinished) { task in
            VStack(alignment: .leading, spacing: 6) {
                Text(task.title).fontWeight(.medium)
                Text(facts(task)).font(.caption).foregroundStyle(Color.mist)
                Picker("What to do with \(task.title)", selection: Binding(
                    get: { choices[task.id] ?? .keep },
                    set: { choices[task.id] = $0 }
                )) {
                    Text("Keep").tag(ReviewChoice.keep)
                    Text("Tomorrow").tag(ReviewChoice.tomorrow)
                    Text("Complete").tag(ReviewChoice.complete)
                }
                .pickerStyle(.segmented).labelsHidden()
                if choices[task.id] != .complete, task.willBeOverdueTomorrow(at: opened) {
                    Label("Will be overdue tomorrow. The deadline stays the same.", systemImage: "exclamationmark.triangle")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
            }
            .padding(10)
            .background(.white.opacity(0.045), in: .rect(cornerRadius: 12))
        }
    }

    @ViewBuilder private func preview(_ changes: [(DayTask, DayTask)]) -> some View {
        ForEach(changes, id: \.0.id) { before, after in
            VStack(alignment: .leading, spacing: 4) {
                Text(before.title).fontWeight(.medium)
                if before.completedAt == nil, after.completedAt != nil { Text("Mark done") }
                if before.planned != after.planned {
                    Text("Move from \(dayName(before.planned)) to \(dayName(after.planned))")
                    Text(facts(after)).foregroundStyle(Color.mist)
                }
                if after.completedAt == nil, before.willBeOverdueTomorrow(at: opened) {
                    Label("Will be overdue tomorrow.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
        }
    }

    private func confirm() {
        now = Date()
        guard !saved, !stale else { return }
        if save(base.reviewing(choices, at: now)) {
            saved = true
            dismiss()
        } else {
            failed = true
        }
    }
}

private func span(_ range: Range<Int>) -> String {
    "\(clock(range.lowerBound)) – \(clock(range.upperBound))"
}

private func dayName(_ day: TaskDay?) -> String {
    day?.date?.formatted(.dateTime.month(.abbreviated).day().year()) ?? "none"
}

private func facts(_ task: DayTask) -> String {
    var parts = ["\(task.priority.rawValue.capitalized) priority"]
    if task.due != nil {
        parts.append("Due \(dayName(task.due))" + (task.dueMinute.map { " at \(clock($0))" } ?? ""))
    }
    if let minutes = task.minutes { parts.append("\(minutes) min") }
    return parts.joined(separator: " · ")
}
