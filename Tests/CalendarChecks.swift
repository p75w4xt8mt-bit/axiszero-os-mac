import Foundation

func checkCalendarAvailability() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Chicago")!

    func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    let today = day(12, 28)
    let selected: Set<String> = ["studio"]
    let available: Set<String> = ["studio", "personal"]
    let unchecked = CalendarAvailability.read(selected: nil, available: available, on: today, calendar: calendar) {
        _ in preconditionFailure("Queried before opting in")
    }
    precondition(unchecked.busy.isEmpty && unchecked.status == "Times unchecked")

    let read = CalendarAvailability.read(selected: selected, available: available, on: today, calendar: calendar) { date in
        precondition(date.start == today && date.end == day(12, 29))
        func record(_ start: TimeInterval, _ end: TimeInterval, id: String = "studio",
                    blocksTime: Bool = true) -> CalendarAvailability.Record {
            .init(calendarID: id, start: today.addingTimeInterval(start), end: today.addingTimeInterval(end),
                  blocksTime: blocksTime)
        }
        return [
            record(-90, 30), record(540 * 60 + 10, 555 * 60), record(550 * 60, 560 * 60 + 1),
            record(561 * 60, 565 * 60), record(600 * 60, 620 * 60, id: "personal"),
            record(650 * 60, 670 * 60, blocksTime: false), record(700 * 60, 750 * 60, blocksTime: false),
            record(800 * 60 + 1, 800 * 60 + 1), record(1439 * 60 + 59, 1450 * 60), record(1440 * 60, 1450 * 60)
        ]
    }
    precondition(read.busy == [0..<1, 540..<565, 1439..<1440] && read.status == "1 calendar checked")
    let localMorning = Calendar(identifier: .gregorian).startOfDay(for: today)
    let task = DayTask(title: "Quote", planned: TaskDay(localMorning), due: TaskDay(localMorning), dueMinute: 720)
    let personal = PersonalDay(tasks: [task])
    let manual = [565..<600]
    let combined = personal.briefing(at: localMorning, busy: manual + read.busy, blockMinutes: 45)
    precondition(combined.block == 600..<645)

    for available in [nil, Set(["personal"])] as [Set<String>?] {
        let unavailable = CalendarAvailability.read(selected: selected, available: available, on: today, calendar: calendar) {
            _ in preconditionFailure("Queried after denial, revocation or removal")
        }
        precondition(unavailable.busy.isEmpty && unavailable.status == "Calendar unavailable · times unchecked")
        let fallback = personal.briefing(at: localMorning, busy: manual + unavailable.busy, blockMinutes: 20)
        precondition(fallback.block == 540..<560)
    }
    let failed = CalendarAvailability.read(selected: selected, available: available, on: today, calendar: calendar) { _ in nil }
    precondition(failed.busy.isEmpty && failed.status == "Calendar unavailable · times unchecked")
    let deselected = CalendarAvailability.read(selected: [], available: available, on: today, calendar: calendar) {
        _ in preconditionFailure("Queried with no calendars selected")
    }
    precondition(deselected.busy.isEmpty && deselected.status == "Select calendars · times unchecked")

    let spring = day(3, 8)
    let gap = CalendarAvailability.read(selected: selected, available: available, on: spring, calendar: calendar) { day in
        precondition(day.duration == 23 * 3600)
        return [.init(calendarID: "studio", start: spring.addingTimeInterval(115 * 60),
                      end: spring.addingTimeInterval(125 * 60))]
    }
    precondition(gap.busy == [115..<185])

    let fall = day(11, 1)
    let repeated = CalendarAvailability.read(selected: selected, available: available, on: fall, calendar: calendar) { day in
        precondition(day.duration == 25 * 3600)
        return [.init(calendarID: "studio", start: fall.addingTimeInterval(115 * 60),
                      end: fall.addingTimeInterval(125 * 60))]
    }
    precondition(repeated.busy == [60..<65, 115..<120])
    let allDay = CalendarAvailability.read(selected: available, available: available, on: fall, calendar: calendar) { day in
        [.init(calendarID: "studio", start: day.start, end: day.end)]
    }
    precondition(allDay.busy == [0..<1440] && allDay.status == "2 calendars checked")
    print("Calendar selection, access loss, busy intervals and daylight saving checks passed")
}
