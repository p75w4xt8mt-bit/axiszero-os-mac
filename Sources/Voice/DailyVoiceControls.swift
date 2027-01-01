import SwiftUI

/// Reads a routine summary aloud. Enhanced voice shows the exact text before sending it. Never listens.
struct DailyVoiceControls: View {
    let voice: AxisZeroVoice
    let summary: String
    @LocalState private var previewing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if voice.phase != .idle {
                Button("Stop", systemImage: "stop.fill", action: voice.stop)
                    .keyboardShortcut(".", modifiers: .command)
            } else if voice.isStandard {
                Button("Read aloud on this Mac", systemImage: "speaker.wave.2") { voice.speak(summary, allowReplay: false) }
            } else {
                Button("Voice preview", systemImage: "speaker.wave.2") { previewing = true }
                    .alert("Read this summary aloud?", isPresented: $previewing) {
                        Button("Send to ElevenLabs and play") { voice.speak(summary, allowReplay: false) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("\(summary)\n\nTo hear this summary, send it to ElevenLabs. This uses credits.")
                    }
            }
            if voice.enabled, let message = voice.message {
                Text(message).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }
}
