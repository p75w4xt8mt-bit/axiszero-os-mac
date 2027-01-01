import SwiftUI

/// One-shot dictation for spoken corrections and context. Hands the transcript to `deliver` and sends nothing to a model.
/// Never attach it to a key or password field.
struct GuidedDictation: View {
    let voice: AxisZeroVoice
    let label: String
    let deliver: (String) -> Void
    /// The voice is shared, so act only on a session this control started.
    @LocalState private var owned = false
    @LocalState private var added = false
    @LocalState private var failure: String?

    init(voice: AxisZeroVoice, label: String, deliver: @escaping (String) -> Void) {
        self.voice = voice
        self.label = label
        self.deliver = deliver
    }

    private var running: Bool { owned && voice.phase != .idle }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if voice.enabled {
                HStack(spacing: 8) {
                    if running && voice.phase == .listening {
                        Button("Done talking", systemImage: "checkmark", action: voice.finishTalking)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Dictate \(label)", systemImage: "mic", action: start)
                            .disabled(voice.phase != .idle)
                            .accessibilityHint("Records until you press Done talking, up to 30 seconds. " + engine)
                    }
                    if running {
                        Button("Stop", systemImage: "stop.fill", action: cancel)
                            .keyboardShortcut(".", modifiers: .command)
                            .accessibilityHint("Discards this recording")
                    }
                }
            }
            Text(status).foregroundStyle(Color.mist)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: status) { AccessibilityNotification.Announcement(status).post() }
        .onChange(of: voice.phase) { old, new in
            if owned && new == .idle { failure = voice.message }
            // Another control took over the shared voice.
            if new == .idle || new == .speaking || (new == .connecting && old != .idle) { owned = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            // The macOS microphone permission prompt takes focus too.
            if running && !voice.requestingPermission { cancel() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in
            if running { cancel() }
        }
        .onDisappear { if running { cancel() } }
    }

    private var status: String {
        guard voice.enabled else { return "Voice is off. Type instead." }
        if running {
            return switch voice.phase {
            case .listening: "Listening. Press Done talking when finished."
            case .transcribing: "Writing your transcript…"
            default: "Connecting…"
            }
        }
        if let problem = failure ?? voice.inputProblem { return problem }
        return added ? "Transcript added. Review it before you send." : engine
    }

    private var engine: String {
        voice.isStandard ? "Mac voice stays on this Mac." : "Voice uses ElevenLabs credits."
    }

    private func start() {
        guard voice.enabled, voice.phase == .idle else { return }
        owned = true
        failure = nil
        added = false
        voice.talk { text in
            added = true
            deliver(text)
        }
    }

    private func cancel() {
        voice.stop()
        owned = false
    }
}
