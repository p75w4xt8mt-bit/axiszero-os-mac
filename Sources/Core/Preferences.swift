import Foundation

enum VoicePreference: String {
    case off, standard, enhanced
}

/// The kind of connection last chosen. Never an account, key, token or address.
enum LastConnection: String {
    case sample, plan, claude, api

    var name: String {
        switch self {
        case .sample: "Sample"
        case .plan: "ChatGPT"
        case .claude: "Claude Code"
        case .api: "API key"
        }
    }

    /// Shown while offline. Reconnecting still needs fresh consent and a button press.
    var reconnectSteps: String? {
        switch self {
        case .sample: nil
        case .plan: "You used ChatGPT last time. Nothing is sent until you allow sharing and choose Use saved sign-in."
        case .claude: "You used Claude Code last time. Nothing is sent until you choose Check Claude Code and allow sharing."
        case .api: "You used this API key last time. Keychain stays closed until you trust the provider and choose Use saved key."
        }
    }
}

/// Remembered choices in app defaults. Reading them never touches Keychain, the network or the microphone.
struct Preferences {
    var defaults = UserDefaults.standard

    var voice: VoicePreference {
        get { defaults.string(forKey: "voicePreference").flatMap(VoicePreference.init) ?? .off }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "voicePreference") }
    }

    var connection: LastConnection {
        get { defaults.string(forKey: "lastConnection").flatMap(LastConnection.init) ?? .sample }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "lastConnection") }
    }
}

extension VoicePreference {
    /// The preference to keep after the Voice picker changes. Enhanced is saved only once its key check succeeds,
    /// and choosing it leaves Mac voice, so a relaunch must not bring Mac voice back.
    func choosing(_ choice: VoicePreference) -> VoicePreference {
        if choice != .enhanced { return choice }
        return self == .enhanced ? .enhanced : .off
    }
}
