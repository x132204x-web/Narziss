import XCTest
@testable import NotchCore

final class DictationTranscriptTests: XCTestCase {
    func testRollingPartialsRetainEarlierSentencesAndFinalDoesNotDuplicateThem() {
        var transcript = DictationTranscript()
        for part in ["Finish the report.", "Call", "Call Alex.", "Buy", "Buy milk."] { transcript.receive(part) }
        XCTAssertEqual(transcript.text, "Finish the report.\nCall Alex.\nBuy milk.")
        transcript.receive("Finish the report. Call Alex. Buy milk.")
        XCTAssertEqual(transcript.text, "Finish the report.\nCall Alex.\nBuy milk.")
    }
    func testRevisionsReplaceOnlyTheCurrentPhrase() {
        var transcript = DictationTranscript()
        transcript.receive("Finish the report.")
        transcript.receive("Call")
        transcript.receive("Call Alice")
        transcript.receive("Call Alex")
        transcript.receive("Call Alex.")
        XCTAssertEqual(transcript.text, "Finish the report.\nCall Alex.")
    }
    func testTimedCorrectionAndRepeatedInstructionAreDistinct() {
        var transcript = DictationTranscript()
        transcript.receive("Meet Alice", audioStart: 1, audioEnd: 3)
        transcript.receive("Call Alex.", audioStart: 1.05, audioEnd: 3.1)
        XCTAssertEqual(transcript.text, "Call Alex.")
        transcript.receive("Call Alex.", audioStart: 6, audioEnd: 8)
        XCTAssertEqual(transcript.text, "Call Alex.\nCall Alex.")
    }
    func testUnpunctuatedRollingWindowKeepsOverlappingWordsOnce() {
        var transcript = DictationTranscript()
        transcript.receive("I need to finish the report and then")
        transcript.receive("and then call Alex")
        transcript.receive("and then call Alex and buy milk")
        XCTAssertEqual(transcript.text, "I need to finish the report and then call Alex and buy milk")
    }
    func testShorterOrEmptyPartialDoesNotEraseSpokenWords() {
        var transcript = DictationTranscript()
        transcript.receive("Finish the report and email Alex")
        transcript.receive("")
        transcript.receive("Finish the report")
        XCTAssertEqual(transcript.text, "Finish the report and email Alex")
    }
    func testChineseSentenceResetsAndCurrentPhraseRevisions() {
        var transcript = DictationTranscript()
        for part in ["今天我要完成报告。", "然后", "然后联系小王", "然后联系小李。"] { transcript.receive(part) }
        XCTAssertEqual(transcript.text, "今天我要完成报告。\n然后联系小李。")
        transcript.receive("今天我要完成报告。然后联系小李。")
        XCTAssertEqual(transcript.text, "今天我要完成报告。\n然后联系小李。")
    }
    func testNewTimedPartialWithTheSameOpeningKeepsThePreviousSentence() {
        var transcript = DictationTranscript()
        transcript.receive("I need to finish the report.", audioStart: 0.5, audioEnd: 3)
        transcript.receive("I need", audioStart: 6, audioEnd: 6.5)
        transcript.receive("I need to buy milk.", audioStart: 6, audioEnd: 8)
        XCTAssertEqual(transcript.text, "I need to finish the report.\nI need to buy milk.")
    }
    func testZeroTimingAndUnpunctuatedSentencesDoNotDiscardEarlierWords() {
        var transcript = DictationTranscript()
        transcript.receive("finish the report", audioStart: 0, audioEnd: 0)
        transcript.receive("buy milk", audioStart: 0, audioEnd: 0)
        XCTAssertEqual(transcript.text, "finish the report\nbuy milk")
    }
    func testSimilarSentenceOpeningsAfterPausesDoNotOverwriteEachOther() {
        var transcript = DictationTranscript()
        transcript.receive("I need to call Alex.")
        transcript.receive("I need to buy milk.")
        XCTAssertEqual(transcript.text, "I need to call Alex.\nI need to buy milk.")
    }
}
