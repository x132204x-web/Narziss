import XCTest
@testable import NarzissNotch
@testable import NotchCore

final class TaskSuggestionsTests: XCTestCase {
    func testSuggestionCleaningPreservesNumbersAndDeduplicates() {
        XCTAssertEqual(TaskSuggestions.cleaned(["1. Call Alex", "- Call Alex", "2026 tax return", " ", "BUY MILK", "buy milk"]),
                       ["Call Alex", "2026 tax return", "BUY MILK"])
    }
    func testDayKeysFollowCivilDatesRatherThanUTC() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-01T09:00:00Z"))
        var la = Calendar(identifier: .gregorian); la.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        var hawaii = la; hawaii.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Honolulu"))
        XCTAssertEqual(DayTask.dayKey(date, calendar: la), "2026-12-01")
        XCTAssertEqual(DayTask.dayKey(date, calendar: hawaii), "2026-11-30")
    }
}

@MainActor
final class DayTaskStoreTests: XCTestCase {
    func testSavedTasksAndManualCompletionSurviveRelaunchAndRepeatExtraction() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tasks.json")
        let date = Date()
        let store = DayTaskStore(url: url)
        var exported: [DayTask] = []
        let sync: (DayTask) throws -> String = { task in exported.append(task); return task.id.uuidString }
        XCTAssertTrue(store.add(["Call Alex", "Buy milk", "call alex"], on: date, calendarID: "test-calendar", sync: sync))
        XCTAssertEqual(exported.count, 2)
        let id = try XCTUnwrap(store.items.first?.id)
        store.toggleDone(id, sync: sync)
        XCTAssertTrue(try XCTUnwrap(exported.last).isDone)
        let reloaded = DayTaskStore(url: url)
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertTrue(try XCTUnwrap(reloaded.items.first).isDone)
        XCTAssertTrue(reloaded.add(["Call Alex"], on: date, calendarID: "test-calendar", sync: sync))
        XCTAssertEqual(exported.count, 3)
        XCTAssertTrue(try XCTUnwrap(reloaded.items.first).isDone)
        XCTAssertEqual(reloaded.pending(on: date), 0)
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: date))
        XCTAssertTrue(reloaded.tasks(on: tomorrow).isEmpty)
        XCTAssertTrue(reloaded.add(["Call Alex"], on: tomorrow, calendarID: nil))
        XCTAssertEqual(reloaded.tasks(on: tomorrow).count, 1)
    }
    func testFailedCalendarExportIsRetriedWithTheSameTaskIdentity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tasks.json")
        let date = Date(); let store = DayTaskStore(url: url)
        XCTAssertFalse(store.add(["Submit report"], on: date, calendarID: "test-calendar", sync: { _ in throw NSError(domain: "test", code: 1) }))
        let id = try XCTUnwrap(store.items.first?.id)
        XCTAssertNotNil(store.error)
        let reloaded = DayTaskStore(url: url)
        XCTAssertEqual(reloaded.pending(on: date), 1)
        XCTAssertTrue(reloaded.add(["Submit report"], on: date, calendarID: "test-calendar", sync: { task in
            XCTAssertEqual(task.id, id)
            XCTAssertEqual(task.eventMarker, store.items.first?.eventMarker)
            return "event-id"
        }))
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.pending(on: date), 0)
        XCTAssertNil(reloaded.error)
    }
    func testUnreadableOrUnwritableStorageDoesNotCreateExternalEvents() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = Data("unreadable fixture".utf8); try original.write(to: root)
        var writes = 0
        let sync: (DayTask) throws -> String = { _ in writes += 1; return "event" }
        XCTAssertFalse(DayTaskStore(url: root).add(["A task"], on: Date(), calendarID: "test", sync: sync))
        XCTAssertEqual(try Data(contentsOf: root), original)
        XCTAssertFalse(DayTaskStore(url: root.appendingPathComponent("tasks.json")).add(["A task"], on: Date(), calendarID: "test", sync: sync))
        XCTAssertEqual(writes, 0)
    }
}
