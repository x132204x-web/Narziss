import XCTest
@testable import NarzissNotch

final class NotchLanguageTests: XCTestCase {
    func testFirstSupportedLanguageWins() {
        XCTAssertEqual(NotchLanguage.preferred(["en-CN", "zh-Hans-CN"]), .english)
        XCTAssertEqual(NotchLanguage.preferred(["fr", "zh-Hans-CN", "en-US"]), .simplifiedChinese)
        XCTAssertEqual(NotchLanguage.preferred(["fr-FR"]), .english)
    }

    @MainActor
    func testLanguageSurvivesAppearanceResetAndRelaunch() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let appearance = NotchAppearance(defaults: defaults)
        for language in NotchLanguage.allCases {
            appearance.language = language
            appearance.reset()
            XCTAssertEqual(NotchAppearance(defaults: defaults).language, language)
        }
    }

    func testChineseResourcesAndFormatArguments() throws {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources")
        let bundle = try XCTUnwrap(Bundle(url: resources))
        XCTAssertEqual(NotchLanguage.simplifiedChinese.string("Settings…", in: bundle), "设置…")
        XCTAssertEqual(NotchLanguage.english.string("Settings…", in: bundle), "Settings…")
        let file = resources.appendingPathComponent("zh-Hans.lproj/Localizable.strings")
        let strings = try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: file))
        for key in NotchTab.allCases.map(\.rawValue) + ["Language", "Appearance", "Timer", "Time’s up", "Add tasks"] {
            XCTAssertNotNil(strings[key], key)
        }
        for (key, translation) in strings {
            let placeholders = #/%(@|lld)/#
            XCTAssertEqual(key.matches(of: placeholders).map { String($0.output.0) },
                           translation.matches(of: placeholders).map { String($0.output.0) }, key)
        }
    }
}
