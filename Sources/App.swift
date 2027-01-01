import Combine
import SwiftUI

@main
struct AxisZeroApp: App {
    private let store = Store()

    var body: some Scene {
        Window("AxisZero OS", id: "main") {
            Root(store: store)
                .frame(minWidth: 760, minHeight: 510)
                .preferredColorScheme(.dark)
                .tint(.iris)
        }
        .defaultSize(width: 1020, height: 690)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        #if !FIRST_USE
        .commands {
            CommandGroup(after: .newItem) {
                QuickCaptureToggle()
                    .disabled(!QuickCapture.shared.enabled && (!store.workspace.setupComplete || store.loadFailed || store.settingUp))
            }
        }
        #endif
    }
}

struct Root: View {
    @Bindable var store: Store
    @LocalState private var confirmingReset = false
    @LocalState private var sampleID = UUID()
    #if !FIRST_USE
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        @Bindable var connection = store.connections
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                Text("AxisZero OS").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                if connection.voice.conversing {
                    Label(connection.voice.phase == .listening ? "Listening" : connection.voice.phase == .speaking ? "Speaking" :
                          connection.voice.phase == .thinking ? "Thinking" : "Connecting",
                          systemImage: connection.voice.phase == .listening ? "mic.fill" : "waveform")
                        .foregroundStyle(Color.sky)
                    Button("End conversation", action: connection.voice.stop)
                        .keyboardShortcut(".", modifiers: .command)
                        .buttonStyle(.borderedProminent)
                } else {
                    Label(connection.mode == .sample && store.workspace.showingTasks ? "On this Mac" : connection.mode.label,
                          systemImage: connection.mode == .sample ? "internaldrive" : "network")
                        .foregroundStyle(Color.mist)
                }
                if !store.loadFailed && !store.settingUp {
                    Button(connection.reconnect.map { "Reconnect \($0.name)" } ?? "Connections") { connection.presented = true }
                        .keyboardShortcut("k", modifiers: .command)
                    Button(store.workspace.hasChanges ? "Resume setup" : "Edit setup") {
                        connection.voice.stop()
                        store.settingUp = true
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    if connection.mode == .sample && !store.workspace.showingTasks {
                        Button("Reset sample") { confirmingReset = true }
                            .confirmationDialog("Reset the sample?", isPresented: $confirmingReset, titleVisibility: .visible) {
                                Button("Reset sample", role: .destructive) {
                                    let next = HiringDecision.undo.applying(to: store.workspace) ?? store.workspace
                                    if store.save(next) { sampleID = UUID() }
                                }
                            } message: {
                                Text("Clear the planner, its pack and the conversation. Keep your tasks, preferences, notes, names and setup progress.")
                            }
                    }
                }
            }
            .controlSize(.small)
            .padding(.leading, 82).padding(.trailing, 30).frame(height: 62)
            Divider()
            #if !FIRST_USE
            if let problem = QuickCapture.shared.problem {
                HStack {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Dismiss") { QuickCapture.shared.problem = nil }
                }
                .font(.callout).padding(8)
            }
            #endif
            if store.loadFailed {
                ContentUnavailableView {
                    Label("Workspace couldn’t open", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Check permissions and try again. If the data is damaged, review an AxisZero backup before replacing it.")
                } actions: {
                    Button("Show in Finder", action: store.reveal)
                    BrainRepairButton(store: store)
                    Button("Try again", action: store.reload).keyboardShortcut(.defaultAction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { frame in
                    ScrollView {
                        Group {
                            if !store.workspace.setupComplete {
                                Onboarding(store: store)
                            } else {
                                Today(store: store, compact: frame.size.height < 540)
                                    .sheet(isPresented: $store.settingUp) {
                                        ScrollView {
                                            Onboarding(store: store)
                                                .padding(20)
                                        }
                                        .frame(width: 720, height: 440)
                                        .background(Color(red: 0.065, green: 0.075, blue: 0.17))
                                        .interactiveDismissDisabled()
                                    }
                            }
                        }
                            .id(sampleID)
                            .id(store.restoreID)
                            .padding(.horizontal, frame.size.width < 900 ? 24 : 44)
                            .padding(.vertical, frame.size.height < 540 ? 12 : 28)
                            .frame(maxWidth: 1120)
                            .frame(maxWidth: .infinity, minHeight: frame.size.height)
                    }
                }
            }
        }
        .font(.system(size: 15))
        .foregroundStyle(.white)
        .background(RadialGradient(colors: [
            Color(red: 0.13, green: 0.16, blue: 0.36),
            Color(red: 0.05, green: 0.06, blue: 0.15),
            Color(red: 0.025, green: 0.03, blue: 0.09)
        ], center: .topLeading, startRadius: 0, endRadius: 1100))
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $connection.presented) {
            ConnectionSheet(connections: connection)
        }
        #if !FIRST_USE
        .onAppear {
            QuickCapture.shared.start { [store, openWindow] in
                NSApp.unhide(nil)
                NSApp.activate()
                NSApp.windows.first { $0.isMiniaturized && $0.canBecomeMain }?.deminiaturize(nil)
                // Keep the current sheet and its first responder, including unsaved task edits.
                guard NSApp.modalWindow == nil, !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else { return }
                openWindow(id: "main")
                store.quickCapture()
            }
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            connection.voice.refreshInputStatus()
            // Renews the queue, clears delivered alerts and re-reads permission after System Settings.
            if !store.loadFailed { store.alerts.sync(store.workspace) }
        }
        .onDisappear {
            connection.presented = false
            connection.select(.sample)
        }
        .alert("Workspace couldn’t save", isPresented: $store.saveFailed) {
            Button("Show in Finder", action: store.reveal)
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check free space and folder permissions, then try again. If the file changed elsewhere, reopen AxisZero OS before retrying.")
        }
    }
}

struct Today: View {
    @Bindable var store: Store
    let compact: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: compact ? 14 : 22) {
                Text(store.workspace.names.workspace).eyebrow().lineLimit(2)
                Text("Today").font(.system(size: compact ? 44 : 54, weight: .medium, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                Picker("Today view", selection: Binding(get: { store.workspace.showingTasks }, set: { selected in
                    var day = store.workspace.personal ?? PersonalDay()
                    day.showingTasks = selected
                    _ = store.savePersonal(day)
                })) {
                    Text("My tasks").tag(true)
                    Text("Example").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden()
                .disabled(store.connections.voice.phase != .idle)
                if let day = store.workspace.personal, day.showingTasks {
                    RoutineControls(store: store) { store.requestedRole = $0 }
                    TimelineView(.everyMinute) { context in
                        PersonalView(day: day, now: context.date, routine: $store.routine,
                                     voice: store.connections.voice, brain: store.brain, openCommand: { store.localCommand = $0 }, save: store.savePersonal)
                    }
                    .sheet(item: $store.routine, onDismiss: { store.connections.voice.stop() }) { routine in
                        switch routine {
                        case .morning:
                            let active = HiringInterview.canDraft(in: store.workspace)
                            MorningBriefingView(day: day, blockMinutes: active ? store.workspace.focusPack?.minutes ?? 30 : nil,
                                                paused: store.workspace.plannerPaused == true, busy: $store.busy,
                                                voice: store.connections.voice)
                        case .evening:
                            EveningReviewView(day: day, voice: store.connections.voice, save: store.savePersonal)
                        }
                    }
                } else {
                    example
                }
            }
            .padding(.top, compact ? 8 : 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            AgentHR(store: store)
                .id(store.connections.conversation)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            store.routine = nil
            store.busy = []
        }
    }

    @ViewBuilder private var example: some View {
        if store.connections.mode != .sample {
            Label(store.connections.model, systemImage: "sparkles").foregroundStyle(Color.sky)
            Text("Ask about your day, or submit tasks for a draft. The example below stays local.")
                .foregroundStyle(Color.mist).lineSpacing(3)
        } else if store.workspace.plannerVersion != nil, store.workspace.plannerPaused != true, let start = suggestedStart(in: store.workspace.sampleSchedule) {
            VStack(alignment: .leading, spacing: 9) {
                Label("Daily Planner  ·  Sample", systemImage: "sparkles").eyebrow()
                Text(clock(start)).font(.system(size: 32, weight: .medium, design: .rounded))
                Text("Spend \(store.workspace.sampleSchedule.duration) minutes on the quote. Nothing booked.")
                    .foregroundStyle(Color.mist).lineSpacing(3)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.linearGradient(colors: [.iris.opacity(0.36), .sky.opacity(0.08)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: .rect(cornerRadius: 16))
        } else {
            Text("Your morning is open. The revised quote is due by noon.")
                .foregroundStyle(Color.mist).font(.title3).lineSpacing(4)
        }
        Divider()
        event("doc.text", Sample.quote, "Due by noon", Sample.schedule.deadline)
        Divider()
        event("person.2", Sample.meeting, "Team meeting", Sample.schedule.busy[0].lowerBound)
        Divider()
        Label("Fictional schedule  ·  On this Mac", systemImage: "lock")
            .font(.callout).foregroundStyle(Color.mist)
    }

    func event(_ icon: String, _ title: String, _ detail: String, _ time: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.sky).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(Color.mist)
            }
            Spacer()
            Text(clock(time)).font(.system(.body, design: .monospaced)).foregroundStyle(Color.mist)
        }
    }
}
