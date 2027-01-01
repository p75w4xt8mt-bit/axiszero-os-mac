import SwiftUI

struct VoiceControls: View {
    let voice: AxisZeroVoice
    @Binding var transcript: String

    let canListen: Bool
    let canGuidePack: Bool
    let recipient: String
    let startConversation: () -> Void
    @LocalState private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if voice.conversing {
                Text(voice.guidingPack ? "Say “Try sample”, “Repeat” or “Cancel”. Approve on screen."
                     : "Try “Open Meeting Notes Assistant”, “Brief me on my day”, “Install a pack” or “Stop listening”.")
            } else if voice.enabled {
                HStack(spacing: 8) {
                    if voice.phase == .listening {
                        Button("Done talking", systemImage: "mic.fill", action: voice.finishTalking)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Talk", systemImage: "mic") {
                            voice.talk { transcript = VoiceAPI.appending($0, to: transcript) }
                        }
                        .disabled(!canListen || voice.phase == .connecting || voice.phase == .transcribing)
                        .accessibilityHint("Records until you press Done talking, up to 30 seconds")
                    }
                    Button(voice.guidingPack ? "End guide" : "Stop", systemImage: "stop.fill", action: voice.stop)
                        .disabled(voice.phase == .idle && !voice.guidingPack)
                        .keyboardShortcut(".", modifiers: .command)
                    Button("Repeat", systemImage: "arrow.counterclockwise", action: voice.repeatLast)
                        .disabled(!voice.canRepeat)
                }
                if canGuidePack || canListen {
                    Button(canGuidePack ? "Guide by voice" : "Start conversation", systemImage: "waveform", action: { confirming = true })
                        .buttonStyle(.borderedProminent)
                        .disabled(voice.phase != .idle || (canListen && !transcript.isEmpty))
                        .alert(canGuidePack ? "Start the pack guide?" : "Start a voice conversation?", isPresented: $confirming) {
                            Button("Start", action: startConversation)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text(voice.isStandard
                                ? "Mac voice listens and reads aloud on this Mac. Commands work locally. Other words stay in the message field until you choose Ask. Only you can approve on screen.\n\nUp to \(VoiceSession.turnLimit) turns, 30 seconds each. Stop anytime with ⌘. or by switching apps."
                                : canGuidePack
                                ? "ElevenLabs uses credits to read the pack settings and transcribe your commands. No chat model is used. Only you can approve on screen. Press ⌘. to stop."
                                : "ElevenLabs transcribes your microphone and reads replies aloud. After each pause, \(recipient) receives your words and up to three recent exchanges automatically. “Install a pack” opens the library. “Brief me on my day” or “Review my day” ends the conversation and opens that routine without the chat model. Pack guidance skips the chat model and uses ElevenLabs credits. Only you can approve on screen. Nearby speech can slip through. Provider charges may apply.\n\nUp to \(VoiceSession.turnLimit) turns, 30 seconds each. Stop anytime with ⌘. or by switching apps.")
                        }
                }
                if canListen && !transcript.isEmpty {
                    Text("Send or clear the text first to start a conversation.").foregroundStyle(.secondary)
                }
            }
            Text(status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: status) { AccessibilityNotification.Announcement(status).post() }
        // Leaving the app never leaves the microphone open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if !voice.requestingPermission && (voice.phase == .listening || voice.guidingPack || voice.conversing) { voice.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in
            voice.stop()
        }
        .onDisappear { voice.stop() }
    }

    private var status: String {
        guard voice.enabled else { return "Voice is off. Typing works as usual." }
        return switch voice.phase {
        case .idle: voice.message ?? voice.inputProblem ?? "Voice is ready."
        case .connecting: "Connecting…"
        case .listening: voice.guidingPack ? "Listening for a pack command." :
            voice.conversing ? "Listening. Pause to send." : "Listening. Press Done talking when finished."
        case .thinking: "Waiting for Agent HR…"
        case .transcribing: "Writing your transcript…"
        case .speaking: "Speaking."
        }
    }
}
