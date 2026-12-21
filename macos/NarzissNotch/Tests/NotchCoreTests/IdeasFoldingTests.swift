import AppKit
import SwiftUI
import XCTest
@testable import NarzissNotch

@MainActor
final class IdeasFoldingTests: XCTestCase {
    func testLeavingMidDraftFoldsAndRestoresTextOnReopening() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = IdeaStore(url: root.appendingPathComponent("ideas.json"))
        let state = NotchState()
        state.tab = .ideas
        state.hover(true)
        _ = NSApplication.shared
        let panel = NotchPanel(contentRect: NSRect(x: -2000, y: -2000, width: 400, height: 320),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        defer { panel.orderOut(nil) }
        let view = IdeasPane(store: store, onModal: { state.interacting = $0 })
            .environmentObject(state.appearance)
        panel.contentView = NSHostingView(rootView: view)
        panel.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(120))
        func textField(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            for subview in view.subviews {
                if let field = textField(subview) { return field }
            }
            return nil
        }
        let field = try XCTUnwrap(textField(try XCTUnwrap(panel.contentView)))
        XCTAssertTrue(panel.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("Try a new idea", replacementRange: NSRange(location: 0, length: 0))
        try await Task.sleep(for: .milliseconds(80))
        state.hover(false)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(state.expanded, "The pointer left while writing, but the notch stayed open")
        XCTAssertTrue(store.items.isEmpty, "Leaving should not submit the draft")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("ideas.json").path))

        // Folding removes IdeasPane from the SwiftUI hierarchy.
        panel.contentView = nil
        state.hover(true)
        panel.contentView = NSHostingView(rootView: view)
        try await Task.sleep(for: .milliseconds(120))
        let reopened = try XCTUnwrap(textField(try XCTUnwrap(panel.contentView)))
        XCTAssertEqual(reopened.stringValue, "Try a new idea")
        XCTAssertTrue(panel.makeFirstResponder(reopened))
        let newEditor = try XCTUnwrap(reopened.currentEditor() as? NSTextView)
        newEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        state.hover(false)
        try await Task.sleep(for: .milliseconds(550))
        XCTAssertEqual(store.items.first?.text, "Try a new idea")
        XCTAssertEqual(store.draft, "")
        XCTAssertFalse(state.pinned)
        XCTAssertFalse(state.interacting, "Submission left the editor active")
        XCTAssertFalse(state.expanded, "Notch stayed open after submitting with the pointer outside")
    }
    func testShowingIdeasFromMenuDoesNotForcePin() async throws {
        let state = NotchState()
        state.showIdeas()
        XCTAssertEqual(state.tab, .ideas)
        XCTAssertFalse(state.pinned)
        state.hover(false)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(state.expanded)
        state.hover(true)
        state.hover(false)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(state.expanded)
        state.pinned = true
        state.showIdeas()
        state.hover(true)
        state.hover(false)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(state.pinned)
        XCTAssertTrue(state.expanded)
    }

    func testEndingInteractionWithPointerAlreadyOutside() async throws {
        let state = NotchState()
        state.tab = .ideas
        state.hover(true)
        state.interacting = true
        state.hover(false)
        state.interacting = false
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(state.expanded, "Finishing an interaction should recheck the pointer")
    }
}
