import EventKit
import SwiftUI

@MainActor @Observable
final class CalendarReader {
    struct CalendarChoice: Identifiable {
        let id: String
        let title: String
        let source: String
        let writable: Bool

        var label: String { source.isEmpty ? title : "\(title) · \(source)" }
    }

    private static let selectionKey = "AxisZero.calendarSelection"
    private var store: EKEventStore?
    fileprivate private(set) var selected: Set<String>?
    fileprivate private(set) var choices: [CalendarChoice] = []
    fileprivate private(set) var hasAccess: Bool?
    fileprivate private(set) var connecting = false

    private var availability = CalendarAvailability.unchecked
    private var checkedDay: DateInterval?
    private var checkedTimeZone: TimeZone?
    var busy: [Range<Int>] { availability.busy }
    var status: String { availability.status }
    var destinations: [CalendarChoice] {
        guard checkedDay != nil, hasAccess == true else { return [] }
        return choices.filter { $0.writable && selected?.contains($0.id) == true }
    }

    init() {
        selected = UserDefaults.standard.stringArray(forKey: Self.selectionKey).map { Set($0) }
    }

    func refresh() {
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)
        guard let selected, !connecting, EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            clearAvailability()
            return
        }

        let store = self.store ?? EKEventStore()
        self.store = store
        hasAccess = true
        let calendars = store.calendars(for: .event)
        choices = calendars.map {
            CalendarChoice(id: $0.calendarIdentifier, title: $0.title, source: $0.source?.title ?? "",
                           writable: $0.allowsContentModifications)
        }.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        let included = calendars.filter { selected.contains($0.calendarIdentifier) }
        checkedDay = nil
        checkedTimeZone = nil
        let result = CalendarAvailability.read(selected: selected, available: Set(choices.map(\.id)),
                                                 on: now, calendar: calendar) { day in
            let events = self.events(in: included, on: day, store: store)
            guard let records = self.records(for: events) else { return nil }
            checkedDay = day
            checkedTimeZone = calendar.timeZone
            return records
        }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            availability = result
        } else {
            clearAvailability()
        }
    }

    func add(_ block: CalendarBlock, destination id: String, personal: PersonalDay,
             blockMinutes: Int?, manualBusy: [Range<Int>]) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        guard block.isCurrent(at: now, calendar: calendar), let blockMinutes else {
            return "This suggestion expired. Refresh and preview a new block."
        }
        guard checkedDay == block.day, checkedTimeZone == block.timeZone, let selected,
              selected.contains(id), !connecting, EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            return "Check your selected calendars and Full Access, then preview again."
        }

        // Read from a fresh store so the confirmation queries current calendars and events.
        let store = EKEventStore()
        let included = store.calendars(for: .event).filter { selected.contains($0.calendarIdentifier) }
        let available = Set(included.map(\.calendarIdentifier))
        guard selected == available,
              let destination = included.first(where: { $0.calendarIdentifier == id && $0.allowsContentModifications }) else {
            return "A selected calendar is unavailable or the destination is read-only. Check your selection."
        }
        let events = self.events(in: included, on: block.day, store: store)
        guard let records = self.records(for: events) else {
            return "Calendar times could not be checked. Refresh and preview again."
        }
        if zip(events, records).contains(where: { event, record in
            block.matches(title: event.title, start: record.start, end: record.end)
        }) {
            return "This calendar block already exists."
        }
        let checked = CalendarAvailability.read(selected: selected, available: available, on: now, calendar: calendar) { _ in records }
        guard block.stillSuggested(in: personal, at: Date(), calendar: Calendar(identifier: .gregorian),
                                   busy: manualBusy + checked.busy, blockMinutes: blockMinutes) else {
            return "The suggested time or task changed. Refresh and preview again."
        }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            return "Calendar access changed. No event was added."
        }

        let claims = URL.applicationSupportDirectory.appending(path: "AxisZero OS/Focus Block Claims", directoryHint: .isDirectory)
        do {
            try block.claim(in: claims)
        } catch CocoaError.fileWriteFileExists {
            return "This start time was already submitted from AxisZero. Check Calendar before adding anything."
        } catch {
            return "AxisZero couldn’t record this attempt. No event was added."
        }

        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              block.isCurrent(at: Date(), calendar: Calendar(identifier: .gregorian)) else {
            return "Calendar access or the suggested time changed. No event was added."
        }
        let event = EKEvent(eventStore: store)
        event.calendar = destination
        event.title = block.title
        event.startDate = block.start
        event.endDate = block.end
        event.timeZone = block.timeZone
        if destination.supportedEventAvailabilities.contains(.busy) { event.availability = .busy }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            return "Focus block added to \(destination.title)."
        } catch {
            return "AxisZero couldn’t verify the save. Check Calendar for the block."
        }
    }

    private func events(in calendars: [EKCalendar], on day: DateInterval, store: EKEventStore) -> [EKEvent] {
        let predicate = store.predicateForEvents(withStart: day.start, end: day.end, calendars: calendars)
        return store.events(matching: predicate)
    }

    private func records(for events: [EKEvent]) -> [CalendarAvailability.Record]? {
        var records: [CalendarAvailability.Record] = []
        for event in events {
            guard let id = event.calendar?.calendarIdentifier,
                  let start = event.startDate, let end = event.endDate else { return nil }
            records.append(.init(calendarID: id, start: start, end: end,
                                 blocksTime: event.availability != .free && event.status != .canceled))
        }
        return records
    }

    fileprivate func connect() async {
        guard !connecting else { return }
        saveSelection(selected ?? [])
        let access = EKEventStore.authorizationStatus(for: .event)
        if access == .notDetermined || access == .writeOnly {
            connecting = true
            let store = self.store ?? EKEventStore()
            self.store = store
            _ = try? await store.requestFullAccessToEvents()
            connecting = false
        }
        refresh()
    }

    fileprivate func choose(_ id: String, included: Bool) {
        guard var selected else { return }
        if included {
            guard hasAccess == true, choices.contains(where: { $0.id == id }) else { return }
            selected.insert(id)
        } else {
            selected.remove(id)
        }
        saveSelection(selected)
        refresh()
    }

    fileprivate func disconnect() {
        selected = nil
        UserDefaults.standard.removeObject(forKey: Self.selectionKey)
        refresh()
    }

    func clearAvailability(recheck: Bool = false) {
        hasAccess = recheck ? nil : false
        checkedDay = nil
        checkedTimeZone = nil
        choices = []
        if !connecting { store = nil }
        availability = recheck || selected == nil ? .unchecked : .unavailable
    }

    private func saveSelection(_ selection: Set<String>) {
        selected = selection
        UserDefaults.standard.set(selection.sorted(), forKey: Self.selectionKey)
    }
}

struct CalendarControls: View {
    let reader: CalendarReader
    @LocalState private var showingDisclosure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showingDisclosure {
                Text("Your Mac asks for Full Access to check busy times on calendars you choose. Morning briefing can add one focus block to a selected writable calendar after you preview it and confirm.")
                    .font(.callout)
                HStack {
                    Button("Continue") {
                        showingDisclosure = false
                        Task { await reader.connect() }
                    }
                    Button("Skip") { showingDisclosure = false }
                }
            } else if reader.connecting {
                ProgressView("Waiting for calendar access")
            } else if let selected = reader.selected, let hasAccess = reader.hasAccess {
                if hasAccess {
                    if reader.choices.isEmpty { Text("No calendars available.").font(.callout) }
                    ForEach(reader.choices) { choice in
                        Toggle(choice.label, isOn: Binding(
                            get: { reader.selected?.contains(choice.id) == true },
                            set: { reader.choose(choice.id, included: $0) }
                        ))
                    }
                } else {
                    Text("Allow Full Access for AxisZero OS in System Settings → Privacy & Security → Calendars.")
                        .font(.callout)
                    Button("Use my calendars") { showingDisclosure = true }
                }
                let missing = selected.subtracting(reader.choices.map(\.id)).sorted()
                ForEach(Array(missing.enumerated()), id: \.element) { index, id in
                    Button("Remove unavailable calendar \(index + 1)") { reader.choose(id, included: false) }
                }
                Button("Disconnect calendars", action: reader.disconnect)
            } else if reader.selected == nil {
                Button("Use my calendars") { showingDisclosure = true }
            }
        }
    }
}
