import XCTest
@testable import NarzissNotch

@MainActor
final class LiveTaskSuggestionsTests: XCTestCase {
    func testSuggestionsAppearAndReviseBeforeRecordingStops() {
        let live = LiveTaskSuggestions(debounce: .seconds(60))
        live.update("Finish the report.")
        XCTAssertEqual(live.titles, ["Finish the report"])
        live.update("Finish the report. Call")
        live.update("Finish the report. Call Alex.")
        XCTAssertEqual(live.titles, ["Finish the report", "Call Alex"])
        live.update("Finish the report. Call Alex. Buy milk.")
        XCTAssertEqual(live.titles, ["Finish the report", "Call Alex", "Buy milk"])
        live.stop()
    }
    func testAnOldModelReplyCannotOverwriteNewerSpeechOrReturnAfterClosing() async {
        var requests: [String: CheckedContinuation<ExtractedTasks, Error>] = [:]
        let first = expectation(description: "First extraction started")
        let second = expectation(description: "Second extraction started")
        let live = LiveTaskSuggestions(debounce: .zero, extract: { text in
            try await withCheckedThrowingContinuation { continuation in
                requests[text] = continuation
                if text == "Call Alex." { first.fulfill() } else { second.fulfill() }
            }
        })
        live.update("Call Alex.")
        await fulfillment(of: [first], timeout: 2)
        live.update("Call Alex. Buy milk.")
        await fulfillment(of: [second], timeout: 2)
        requests["Call Alex."]?.resume(returning: ExtractedTasks(titles: ["Stale result"], note: nil))
        await Task.yield()
        XCTAssertEqual(live.titles, ["Call Alex", "Buy milk"])
        live.stop()
        requests["Call Alex. Buy milk."]?.resume(returning: ExtractedTasks(titles: ["Late result"], note: nil))
        await Task.yield()
        XCTAssertEqual(live.titles, ["Call Alex", "Buy milk"])
        XCTAssertFalse(live.isUpdating)
    }
    func testLatestModelRefinementAppearsWithoutAnExplicitStop() async {
        let complete = expectation(description: "Model replied")
        let live = LiveTaskSuggestions(debounce: .zero, extract: { _ in
            defer { complete.fulfill() }
            return ExtractedTasks(titles: ["Call Alex about the report"], note: "Fixture")
        })
        live.update("I should call Alex about the report.")
        await fulfillment(of: [complete], timeout: 2)
        await Task.yield()
        XCTAssertEqual(live.titles, ["Call Alex about the report"])
        XCTAssertEqual(live.note, "Fixture")
        live.stop()
    }
}
