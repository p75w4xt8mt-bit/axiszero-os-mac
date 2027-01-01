import SwiftUI

struct SalesInstall: View {
    let store: Store
    let pack: SalesPack
    let guided: Bool
    @Environment(\.dismiss) private var dismiss
    @LocalState private var passed = false
    @LocalState private var message: String?
    private var voice: AxisZeroVoice { store.connections.voice }

    private var intro: String {
        "Sales Assistant version \(pack.version). Follow up after \(pack.waitDays) days. Nothing is sent. Say Try sample or Cancel."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sales Assistant · v\(pack.version)").font(.title2.bold())
            Text("Keeps records on this Mac and drafts follow-ups after \(pack.waitDays) days. It cannot read your inbox or send mail. Voice and model rewrites are optional and may cost extra.")
            Text("Local sample · \(pack.samples.count) records on \(pack.asOf). No records will be imported.")
            if passed {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(Array(zip(pack.samples, pack.expected)), id: \.0.id) { lead, group in
                            Text(verbatim: "\(lead.client) · \(lead.stage) · \(group)")
                        }
                        Divider()
                        Text(verbatim: pack.introduction)
                        Text(verbatim: pack.followUp)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let message { Text(message).foregroundStyle(Color.sky) }
            if voice.enabled {
                if voice.phase == .idle && !passed {
                    Button(voice.isStandard ? "Start Mac voice guide" : "Start voice guide · uses ElevenLabs credits", action: guide)
                } else if voice.phase != .idle {
                    Button(voice.phase == .listening ? "Listening · Stop" : "Stop voice", action: voice.stop)
                        .keyboardShortcut(".", modifiers: .command)
                }
                if let status = voice.message { Text(status).font(.callout) }
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if passed {
                    Button("Install Sales Assistant") {
                        guard let next = try? pack.installing(in: store.workspace), store.save(next) else {
                            store.saveFailed = false
                            message = "Couldn’t save. Reopen the workspace and try again."
                            return
                        }
                        dismiss()
                    }.disabled(voice.phase != .idle).buttonStyle(.borderedProminent)
                } else {
                    Button("Try sample") { voice.stop(); test() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24).frame(width: 530, height: 460, alignment: .topLeading)
        .onAppear { if guided { guide() } }
    }

    private func test() {
        passed = pack.verify()
        let drafts = pack.expected.filter { $0 == "draft" }.count
        message = passed ? "Sample passed. \(drafts) follow-ups. Review the templates and click Install Sales Assistant to continue."
                         : "Sample failed. Nothing was installed."
    }

    private func guide() {
        voice.converse(packIntroduction: intro) { command in
            switch PackCommand(command) {
            case .trySample:
                test()
                return (message ?? "Check the result on screen.", true)
            case .cancel:
                dismiss()
                throw CancellationError()
            case .repeatGuide: return (intro, false)
            case .unknown: return ("Say Try sample or Cancel. Approval stays on screen.", false)
            }
        }
    }
}
