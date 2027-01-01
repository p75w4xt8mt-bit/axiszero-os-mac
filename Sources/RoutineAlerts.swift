import SwiftUI
@preconcurrency import UserNotifications

/// Opt-in Mac notifications for saved reminders. Notification Center delivers them, so nothing runs in the background.
/// The choice is a Mac preference, not workspace data.
@MainActor @Observable
final class RoutineAlerts {
    enum Issue { case blocked, unavailable, failed }

    // A denied Mac can also throw notificationsNotAllowed. Use the current setting for recovery.
    nonisolated static func permissionIssue(_ status: UNAuthorizationStatus) -> Issue? {
        if status == .authorized || status == .provisional { return nil }
        return status == .denied ? .blocked : .unavailable
    }

    #if FIRST_USE
    static let available = false
    #else
    // An unbundled build has no Notification Center identity, and asking for one traps.
    static let available = Bundle.main.bundleIdentifier != nil
    #endif
    private static let key = "routineNotifications"

    private(set) var enabled = available && UserDefaults.standard.bool(forKey: key)
    private(set) var issue: Issue?
    private(set) var requesting = false
    @ObservationIgnored private var last: Task<Void, Never>?

    /// Only this asks for permission, and only after the owner turns the switch on.
    func setEnabled(_ on: Bool) async {
        guard Self.available, !requesting else { return }
        if on {
            requesting = true
            defer { requesting = false }
            do {
                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            } catch {
                #if DEBUG
                let failure = error as NSError
                print("Notification request failed (\(failure.domain) \(failure.code)).")
                #endif
            }
        }
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.key)
    }

    /// Replaces everything queued or delivered with the workspace's coming runs. Runs in order, so the latest wins.
    func sync(_ workspace: Workspace) {
        guard Self.available else { return }
        let runs = enabled ? workspace.alertRuns(after: Date()) : []
        let wanted = enabled
        last = Task { [last] in
            await last?.value
            let center = UNUserNotificationCenter.current()
            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()
            guard wanted else { return issue = nil }
            let status = await center.notificationSettings().authorizationStatus
            if let problem = Self.permissionIssue(status) {
                issue = problem
                return
            }
            // The alert names nothing: it can show on a locked screen.
            let content = UNMutableNotificationContent()
            content.title = "Reminder ready"
            content.body = "Open My tasks in AxisZero OS to see it."
            content.sound = .default
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .autoupdatingCurrent
            var failed = false
            for run in runs {
                var parts = run.repeatAt ?? calendar.dateComponents([.year, .month, .day, .hour, .minute], from: run.date)
                parts.calendar = calendar
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: run.repeatAt != nil)
                do {
                    try await center.add(UNNotificationRequest(identifier: run.id, content: content, trigger: trigger))
                } catch {
                    failed = true
                }
            }
            issue = failed ? .failed : nil
        }
    }
}
