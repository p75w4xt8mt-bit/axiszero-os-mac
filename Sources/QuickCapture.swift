#if !FIRST_USE
import Carbon.HIToolbox
import SwiftUI

/// One application event handler for the lifetime of the process, even if the window closes.
@MainActor @Observable
final class QuickCapture {
    static let shared = QuickCapture()
    private static let keyID = EventHotKeyID(signature: 0x415A5143, id: 1) // AZQC
    private let preference = "globalQuickCapture"
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var action: (() -> Void)?
    var problem: String?

    private init() {}

    func start(_ action: @escaping () -> Void) {
        self.action = action
        if UserDefaults.standard.bool(forKey: preference) { enabled = true }
    }

    var enabled: Bool {
        get { hotKey != nil }
        set {
            guard newValue != enabled else { return }
            problem = nil
            if let hotKey {
                guard UnregisterEventHotKey(hotKey) == noErr else {
                    UserDefaults.standard.set(false, forKey: preference)
                    problem = "Couldn’t release ⌥⇧⌘N. Quit AxisZero OS to release the shortcut."
                    return
                }
                self.hotKey = nil
            } else {
                let status = register()
                if status != noErr {
                    problem = status == eventHotKeyExistsErr
                        ? "⌥⇧⌘N is already in use. Free it in the other app, then enable quick capture again in File."
                        : "Couldn’t enable quick capture (\(status)). Retry in File or use Add task in My tasks."
                }
            }
            UserDefaults.standard.set(enabled, forKey: preference)
        }
    }

    private func register() -> OSStatus {
        let target = GetApplicationEventTarget()
        if handler == nil {
            var press = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(target, { _, event, _ in
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == QuickCapture.keyID.signature, id.id == QuickCapture.keyID.id
                else { return OSStatus(eventNotHandledErr) }
                MainActor.assumeIsolated {
                    if QuickCapture.shared.enabled { QuickCapture.shared.action?() }
                }
                return noErr
            }, 1, &press, nil, &handler)
            guard status == noErr else { return status }
        }
        var registration: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(optionKey | shiftKey | cmdKey), Self.keyID,
                                         target, OptionBits(kEventHotKeyExclusive), &registration)
        if status == noErr { hotKey = registration }
        return status
    }
}

struct QuickCaptureToggle: View {
    @Bindable private var shortcut = QuickCapture.shared

    var body: some View {
        Toggle("Quick capture from any app (⌥⇧⌘N)", isOn: $shortcut.enabled)
            .help("Open Add task with Option-Shift-Command-N while AxisZero OS is running.")
    }
}
#endif
