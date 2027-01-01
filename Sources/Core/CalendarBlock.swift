import Foundation

struct CalendarBlock {
    let title: String
    let minutes: Range<Int>
    let day: DateInterval
    let timeZone: TimeZone
    let start: Date
    let end: Date

    init?(title: String, minutes: Range<Int>, on date: Date, calendar: Calendar) {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !minutes.isEmpty, minutes.lowerBound >= 0, minutes.upperBound < 1440,
              let day = calendar.dateInterval(of: .day, for: date) else { return nil }

        func instant(_ minute: Int) -> Date? {
            let time = DateComponents(hour: minute / 60, minute: minute % 60, second: 0)
            let anchor = day.start.addingTimeInterval(-1)
            let first = calendar.nextDate(after: anchor, matching: time, matchingPolicy: .strict, repeatedTimePolicy: .first)
            let last = calendar.nextDate(after: anchor, matching: time, matchingPolicy: .strict, repeatedTimePolicy: .last)
            guard first == last, let first, first < day.end else { return nil }
            return first
        }

        // Require an unambiguous local time and the same wall-clock and elapsed duration.
        guard let start = instant(minutes.lowerBound), let end = instant(minutes.upperBound),
              start >= date, end.timeIntervalSince(start) == Double(minutes.count) * 60 else { return nil }
        self.title = title
        self.minutes = minutes
        self.day = day
        timeZone = calendar.timeZone
        self.start = start
        self.end = end
    }

    func isCurrent(at now: Date, calendar: Calendar) -> Bool {
        calendar.timeZone == timeZone && calendar.dateInterval(of: .day, for: now) == day && now <= start
    }

    func matches(title: String?, start: Date, end: Date) -> Bool {
        title == self.title && start == self.start && end == self.end
    }

    func stillSuggested(in personal: PersonalDay, at now: Date, calendar: Calendar,
                        busy: [Range<Int>], blockMinutes: Int) -> Bool {
        guard isCurrent(at: now, calendar: calendar) else { return false }
        let briefing = personal.briefing(at: now, busy: busy, blockMinutes: blockMinutes)
        return briefing.block == minutes && briefing.priorities.first?.title == title
    }

    // Keep the claim even if EventKit throws. A failed response can leave the save's outcome unknown.
    // A claim stores only the start instant and also prevents two app instances from retrying that slot.
    func claim(in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let slot = directory.appending(path: String(Int(start.timeIntervalSince1970)), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: false)
    }
}
