import EventKit
import XCTest
import NotchCore
@testable import NarzissNotch

// Use real EventKit objects but keep every lookup and write inside this test.
private final class TaskEventStore: EKEventStore {
    lazy var destination: EKCalendar = {
        let calendar = EKCalendar(for: .event, eventStore: self)
        calendar.title = "Test calendar"
        return calendar
    }()
    var saved: [EKEvent] = []
    override var defaultCalendarForNewEvents: EKCalendar? { destination }
    override func calendars(for entityType: EKEntityType) -> [EKCalendar] { [destination] }
    override func calendar(withIdentifier identifier: String) -> EKCalendar? {
        identifier == destination.calendarIdentifier ? destination : nil
    }
    override func calendarItem(withIdentifier identifier: String) -> EKCalendarItem? {
        saved.first { $0.calendarItemIdentifier == identifier }
    }
    override func events(matching predicate: NSPredicate) -> [EKEvent] { saved }
    override func save(_ event: EKEvent, span: EKSpan) throws {
        if !saved.contains(where: { $0 === event }) { saved.append(event) }
    }
}

@MainActor
final class TaskCalendarTests: XCTestCase {
    func testTaskAppearsInAppleCalendarAndSelectedDayWithoutDuplicates() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tasks = DayTaskStore(url: folder.appendingPathComponent("tasks.json"))
        let events = TaskEventStore()
        let calendar = CalendarStore(store: events, readAuthorization: { .fullAccess }, isPreview: false)
        let day = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23)))
        calendar.select(day)
        let destination = try XCTUnwrap(calendar.defaultTaskCalendarID)
        XCTAssertTrue(tasks.add(["writing"], on: day, calendarID: destination, sync: calendar.syncTaskEvent))
        let event = try XCTUnwrap(events.saved.first)
        let task = try XCTUnwrap(tasks.items.first)
        XCTAssertEqual(event.calendar.calendarIdentifier, destination)
        XCTAssertEqual(event.calendarItemIdentifier, task.eventID)
        XCTAssertEqual(event.startDate, day)
        // EventKit can report the end as the final second of the day or the following midnight.
        let midnight = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: day))
        XCTAssertEqual(event.endDate.timeIntervalSince(midnight), 0, accuracy: 1)
        XCTAssertTrue(event.isAllDay)
        XCTAssertEqual(calendar.events.map(\.title), ["writing"])
        XCTAssertTrue(tasks.add(["writing"], on: day, calendarID: destination, sync: calendar.syncTaskEvent))
        tasks.toggleDone(task.id, sync: calendar.syncTaskEvent)
        XCTAssertEqual(events.saved.count, 1)
        XCTAssertEqual(calendar.events.map(\.title), ["✓ writing"])
    }
}
