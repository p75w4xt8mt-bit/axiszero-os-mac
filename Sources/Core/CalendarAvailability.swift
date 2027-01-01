import Foundation

struct CalendarAvailability {
    struct Record {
        let calendarID: String
        let start: Date
        let end: Date
        var blocksTime = true
    }

    static let unchecked = Self(busy: [], status: "Times unchecked")
    static let unavailable = Self(busy: [], status: "Calendar unavailable · times unchecked")

    let busy: [Range<Int>]
    let status: String

    static func read(selected: Set<String>?, available: Set<String>?, on date: Date, calendar: Calendar,
                     records: (DateInterval) -> [Record]?) -> Self {
        guard let selected else { return .unchecked }
        guard let available, selected.isSubset(of: available),
              let day = calendar.dateInterval(of: .day, for: date) else {
            return .unavailable
        }
        let count = selected.count
        if count == 0 { return Self(busy: [], status: "Select calendars · times unchecked") }
        guard let records = records(day) else {
            return .unavailable
        }

        var occupied = IndexSet()
        for record in records where record.blocksTime && selected.contains(record.calendarID) {
            let start = max(record.start, day.start)
            let end = min(record.end, day.end)
            guard start < end else { continue }
            let first = Int(floor(start.timeIntervalSince(day.start) / 60))
            let last = Int(ceil(end.timeIntervalSince(day.start) / 60))
            occupied.insert(integersIn: first..<last)
        }

        let status = count == 1 ? "1 calendar checked" : "\(count) calendars checked"
        if day.duration == 86400 { return Self(busy: Array(occupied.rangeView), status: status) }
        // The planner uses wall time. Skip nonexistent minutes and block both copies
        // of a repeated minute if either copy is occupied.
        var unavailable = IndexSet(integersIn: 0..<1440)
        var busy = IndexSet()
        for elapsed in 0..<Int(ceil(day.duration / 60)) {
            let instant = day.start.addingTimeInterval(Double(elapsed) * 60)
            let parts = calendar.dateComponents([.hour, .minute], from: instant)
            guard let hour = parts.hour, let minute = parts.minute else { continue }
            let wallMinute = hour * 60 + minute
            unavailable.remove(wallMinute)
            if occupied.contains(elapsed) { busy.insert(wallMinute) }
        }
        busy.formUnion(unavailable)
        return Self(busy: Array(busy.rangeView), status: status)
    }
}
