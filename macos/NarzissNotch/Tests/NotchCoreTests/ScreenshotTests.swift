import AppKit
import XCTest
import NotchCore
@testable import NarzissNotch

@MainActor
final class ScreenshotTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let suite = "screenshots-\(UUID().uuidString)"
    private let board = NSPasteboard.withUniqueName()
    private var folder: URL { root.appendingPathComponent("shots") }

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        board.releaseGlobally()
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: root)
    }

    private func makeStore() -> ClipboardStore {
        ClipboardStore(directory: root, defaults: UserDefaults(suiteName: suite), pasteboard: board,
                       screenshotDirectory: folder, isPreview: false)
    }

    private func png() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.setColor(.blue, atX: 1, y: 1)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    @discardableResult
    private func saveScreenshot(_ name: String) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try png().write(to: file)
        let marker = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        let status = marker.withUnsafeBytes {
            setxattr(file.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, $0.count, 0, 0)
        }
        XCTAssertEqual(status, 0)
        return file
    }

    private func waitForImage(_ store: ClipboardStore) async throws {
        for _ in 0..<60 {
            if store.history.items.contains(where: \.isImage) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Screenshot was not detected. \(store.screenshotError ?? "")")
    }

    func testFileBecomesPasteableAndPersistsWithoutOriginal() async throws {
        try saveScreenshot("old.png")
        let store = makeStore()
        store.start()
        try png().write(to: folder.appendingPathComponent("Screenshot ordinary.png"))
        let file = try saveScreenshot("截屏.png")
        let data = try Data(contentsOf: file)
        try await waitForImage(store)
        XCTAssertEqual(board.data(forType: .png), data)
        XCTAssertNotNil(NSImage(pasteboard: board))
        XCTAssertEqual(try Data(contentsOf: file), data)
        store.capture()
        XCTAssertEqual(store.history.items.count, 1)
        let clip = try XCTUnwrap(store.history.items.first)
        XCTAssertNotNil(store.thumbnail(for: clip))
        try FileManager.default.removeItem(at: file)
        store.stop()
        board.clearContents()
        let restored = makeStore()
        XCTAssertEqual(restored.history.items.first, clip)
        restored.copy(clip)
        XCTAssertEqual(board.data(forType: .png), data)
        restored.capture()
        XCTAssertEqual(restored.history.items.count, 1)
        restored.remove(clip)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ClipImages(root: root).url(for: clip).path))
        XCTAssertEqual(board.data(forType: .png), data)
    }

    func testTIFFClipboardImageIsRestoredAsPNGAndDisabledCaptureIgnoresIt() async throws {
        let store = makeStore()
        let image = try XCTUnwrap(NSImage(data: png()))
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        board.clearContents()
        board.setData(tiff, forType: .tiff)
        store.capture()
        let clip = try XCTUnwrap(store.history.items.first)
        store.copy(clip)
        let restored = try XCTUnwrap(board.data(forType: .png))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: restored))
        XCTAssertEqual(bitmap.pixelsWide, 8)
        XCTAssertEqual(bitmap.pixelsHigh, 4)
        store.copyScreenshots = false
        board.clearContents()
        board.setData(tiff, forType: .tiff)
        store.capture()
        XCTAssertEqual(store.history.items, [clip])
    }

    func testNewerCopyWinsAndPausedScreenshotsAreSkipped() async throws {
        let store = makeStore()
        store.start()
        defer { store.stop() }
        store.isEnabled = false
        try saveScreenshot("paused.png")
        store.isEnabled = true
        try saveScreenshot("active.png")
        board.clearContents()
        board.setString("newer copy", forType: .string)
        try await waitForImage(store)
        XCTAssertEqual(board.string(forType: .string), "newer copy")
        XCTAssertEqual(store.history.items.filter(\.isImage).count, 1)
        store.copyScreenshots = false
        try saveScreenshot("disabled.png")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(store.history.items.filter(\.isImage).count, 1)
        XCTAssertFalse(makeStore().copyScreenshots)
    }

    func testClipboardImagesRespectPrivacyFlagsAndClear() async throws {
        let store = makeStore()
        let image = try png()
        board.declareTypes([.png, .init("org.nspasteboard.ConcealedType")], owner: nil)
        board.setData(image, forType: .png)
        store.capture()
        XCTAssertTrue(store.history.items.isEmpty)
        board.clearContents()
        board.setData(image, forType: .png)
        store.capture()
        let clip = try XCTUnwrap(store.history.items.first)
        XCTAssertTrue(clip.isImage)
        let url = ClipImages(root: root).url(for: clip)
        XCTAssertEqual(try Data(contentsOf: url), image)
        store.clearAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(board.data(forType: .png), image)
    }

    func testImageBudgetDoesNotEvictTextAndOldTextArchiveStillLoads() async throws {
        let id = UUID()
        let old = Data(#"[{"id":"\#(id.uuidString)","text":"note","isPinned":false}]"#.utf8)
        var history = ClipboardHistory(items: try JSONDecoder().decode([Clip].self, from: old))
        let first = Clip(text: "Screenshot", imageBytes: ClipboardHistory.imageBudget)
        let second = Clip(text: "Screenshot", imageBytes: 1000)
        history.recordImage(first)
        history.recordImage(second)
        XCTAssertEqual(history.items.map(\.id), [second.id, id])
        history.record("Screenshot")
        XCTAssertEqual(history.matching("screenshot").count, 2)
    }
}
