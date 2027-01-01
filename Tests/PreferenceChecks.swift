import Foundation

func checkPreferences() {
    let suite = "AxisZeroChecks." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)

    // A first launch starts offline with voice off.
    precondition(preferences.voice == .off && preferences.connection == .sample)

    // Choices survive a relaunch, and only the two labels are stored.
    preferences.voice = .standard
    preferences.connection = .api
    let relaunched = Preferences(defaults: defaults)
    precondition(relaunched.voice == .standard && relaunched.connection == .api)
    precondition(defaults.persistentDomain(forName: suite)! as NSDictionary
                 == ["voicePreference": "standard", "lastConnection": "api"] as NSDictionary)

    // Unreadable values fall back to offline and off.
    defaults.set("cloud", forKey: "voicePreference")
    defaults.set(7, forKey: "lastConnection")
    precondition(relaunched.voice == .off && relaunched.connection == .sample)

    // Off and Mac voice save at once. Enhanced waits for its key check and never leaves Mac voice saved.
    precondition(VoicePreference.enhanced.choosing(.off) == .off)
    precondition(VoicePreference.off.choosing(.standard) == .standard)
    precondition(VoicePreference.standard.choosing(.enhanced) == .off)
    precondition(VoicePreference.off.choosing(.enhanced) == .off)
    precondition(VoicePreference.enhanced.choosing(.enhanced) == .enhanced)

    // Sample offers nothing to reconnect. Every other kind says what still gates it.
    precondition(LastConnection.sample.reconnectSteps == nil)
    for kind in [LastConnection.plan, .claude, .api] { precondition(kind.reconnectSteps!.contains("until")) }
    print("Preference relaunch, fallback and reconnect checks passed")
}
