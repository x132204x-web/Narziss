import XCTest
@testable import NarzissNotch
@testable import NotchCore

final class TaskSuggestionsTests: XCTestCase {
    func testEnglishActionsSplitWithoutSplittingCompoundObjects() {
        XCTAssertEqual(TaskSuggestions.basicExtraction("Today I need to finish the report, call Alex, and buy bread and milk. I already completed laundry."),
                       ["finish the report", "call Alex", "buy bread and milk"])
    }
    func testNaturalSpokenIntentIsNotLostWhenAnActionIsOutsideTheVerbList() {
        XCTAssertEqual(TaskSuggestions.basicExtraction("With my team, I need to decide the project schedule with my team. I also need to troubleshoot the printer. Then I want to call Alex."),
                       ["decide the project schedule with my team", "troubleshoot the printer", "call Alex"])
    }
    func testChineseTasksAndAlreadyCompletedActions() {
        XCTAssertEqual(TaskSuggestions.basicExtraction("今天我要完成报告，然后买牛奶。我已经提交申请。"), ["完成报告", "买牛奶"])
        XCTAssertEqual(TaskSuggestions.basicExtraction("The weather is nice. I already finished laundry. I don't need to pay that bill."), [])
    }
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

@MainActor
final class DaySpeechRecorderTests: XCTestCase {
    func testNewSentencePartialCannotEraseEarlierUnfinalizedSentences() async {
        let capture = FakeDaySpeechCapture()
        let recorder = DaySpeechRecorder(authorize: { true }, makeCapture: { capture })
        await recorder.start(language: "en-US")
        capture.emit(text: "Finish the report.")
        capture.emit(text: "Call")
        XCTAssertTrue(recorder.transcript.contains("Finish the report."), "A partial for a later sentence must retain the earlier sentence")
        capture.emit(text: "Call Alex.")
        XCTAssertEqual(recorder.transcript, "Finish the report.\nCall Alex.")
        capture.onFinish = { capture.emit(text: "Call Alex.", final: true) }
        let savedPlan = await recorder.finish()
        XCTAssertEqual(savedPlan, "Finish the report.\nCall Alex.")
    }
    func testRollingSpeechSurvivesStopExtractionSaveAndRelaunch() async throws {
        let capture = FakeDaySpeechCapture()
        let recorder = DaySpeechRecorder(authorize: { true }, makeCapture: { capture })
        await recorder.start(language: "en-US")
        for phrase in ["Finish the report.", "Call", "Call Alex.", "Buy", "Buy bread and milk."] { capture.emit(text: phrase) }
        capture.onFinish = { capture.emit(text: "Finish the report. Call Alex. Buy bread and milk.", final: true) }
        let plan = await recorder.finish()
        let titles = TaskSuggestions.basicExtraction(plan)
        XCTAssertEqual(titles, ["Finish the report", "Call Alex", "Buy bread and milk"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tasks.json")
        let store = DayTaskStore(url: url)
        var events: [String] = []
        XCTAssertTrue(store.add(titles, on: Date(), calendarID: "fixture", sync: { task in
            events.append(task.title); return task.id.uuidString
        }))
        XCTAssertEqual(events, titles)
        XCTAssertEqual(DayTaskStore(url: url).items.map(\.title), titles)
    }
    func testRecordMoreRetainsTypedAndPreviouslySpokenWords() async {
        let capture = FakeDaySpeechCapture()
        let recorder = DaySpeechRecorder(authorize: { true }, makeCapture: { capture })
        recorder.transcript = "Email Sam."
        await recorder.start(language: "en-US")
        capture.emit(text: "Call Alex.")
        capture.onFinish = { capture.emit(text: "Call Alex.", final: true) }
        _ = await recorder.finish()
        let oldCallback = capture.receive
        await recorder.start(language: "en-US")
        oldCallback?(DaySpeechUpdate(text: "Old result", isFinal: true))
        capture.emit(text: "Buy milk.")
        capture.emit(text: "Finish the report.")
        XCTAssertEqual(recorder.transcript, "Email Sam.\nCall Alex.\nBuy milk.\nFinish the report.")
        recorder.cancel()
    }
    func testSentenceFinalsKeepRecordingAndAccumulateUntilExplicitStop() async {
        let capture = FakeDaySpeechCapture()
        let recorder = DaySpeechRecorder(authorize: { true }, makeCapture: { capture })
        await recorder.start(language: "en-US")
        capture.emit(text: "Finish the report.", final: true)
        XCTAssertTrue(recorder.isRecording, "A sentence ending must not stop the user's recording")
        XCTAssertEqual(capture.nextCount, 1)
        capture.emit(text: "Call Alex.", final: true)
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(recorder.transcript, "Finish the report.\nCall Alex.")
        XCTAssertEqual(capture.cancelCount, 0, "Keep the microphone session alive between sentences")
        capture.onFinish = { capture.emit(text: "Buy bread and milk.", final: true) }
        let text = await recorder.finish()
        XCTAssertEqual(text, "Finish the report.\nCall Alex.\nBuy bread and milk.")
        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(recorder.isBusy)
        XCTAssertEqual(capture.nextCount, 2, "Explicit Stop must not restart recognition")
    }
    func testSilenceAndPartialRevisionsKeepOneContinuousTranscript() async {
        let capture = FakeDaySpeechCapture()
        let recorder = DaySpeechRecorder(authorize: { true }, makeCapture: { capture })
        await recorder.start(language: "en-US")
        capture.emit(error: NSError(domain: "kAFAssistantErrorDomain", code: 1110))
        XCTAssertTrue(recorder.isRecording)
        XCTAssertNil(recorder.error)
        let oldCallback = capture.receive
        capture.emit(text: "Call")
        capture.emit(text: "Call Alex.", final: true)
        oldCallback?(DaySpeechUpdate(text: "Stale callback", isFinal: true))
        capture.emit(text: "Buy")
        capture.emit(text: "Buy milk.")
        XCTAssertEqual(recorder.transcript, "Call Alex.\nBuy milk.")
        recorder.cancel()
        capture.emit(text: "Late result", final: true)
        XCTAssertEqual(recorder.transcript, "Call Alex.\nBuy milk.")
        XCTAssertFalse(recorder.isRecording)
    }
    func testRealRecognitionFailurePreservesThePlanAndStopsCapture() async {
        let capture = FakeDaySpeechCapture()
        let recorder = DaySpeechRecorder(authorize: { true }, makeCapture: { capture })
        await recorder.start(language: "en-US")
        capture.emit(text: "Finish the report.")
        capture.emit(error: NSError(domain: "kAFAssistantErrorDomain", code: 1700))
        XCTAssertFalse(recorder.isRecording)
        XCTAssertNotNil(recorder.error)
        XCTAssertEqual(recorder.transcript, "Finish the report.")
        XCTAssertEqual(capture.cancelCount, 1)
    }
    func testDeniedPermissionsLeaveRecordingOffAndAllowTyping() async {
        let recorder = DaySpeechRecorder(authorize: { false })
        recorder.transcript = "Typed plan"
        await recorder.start(language: "en-US")
        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(recorder.isBusy)
        XCTAssertNotNil(recorder.error)
        XCTAssertEqual(recorder.transcript, "Typed plan")
    }
    func testClosingDuringPermissionRequestCannotStartMicrophoneLater() async {
        var permission: CheckedContinuation<Bool, Never>?
        let requested = expectation(description: "Permission requested")
        let recorder = DaySpeechRecorder(authorize: {
            await withCheckedContinuation { permission = $0; requested.fulfill() }
        })
        let start = Task { await recorder.start(language: "en-US") }
        await fulfillment(of: [requested], timeout: 2)
        recorder.cancel()
        permission?.resume(returning: true)
        await start.value
        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(recorder.isBusy)
        XCTAssertNil(recorder.error)
    }
}

@MainActor
private final class FakeDaySpeechCapture: DaySpeechCapture {
    var receive: ((DaySpeechUpdate) -> Void)?
    var nextCount = 0
    var cancelCount = 0
    var onFinish: (() -> Void)?
    func start(language: String, receive: @escaping (DaySpeechUpdate) -> Void) throws { self.receive = receive }
    func nextUtterance(receive: @escaping (DaySpeechUpdate) -> Void) throws { nextCount += 1; self.receive = receive }
    func finish() { onFinish?() }
    func cancel() { cancelCount += 1 }
    func emit(text: String? = nil, final: Bool = false, error: Error? = nil) {
        receive?(DaySpeechUpdate(text: text, isFinal: final, error: error))
    }
}
