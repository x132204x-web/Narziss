import Foundation

enum NotchLanguage: String, CaseIterable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var name: String {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }

    static let defaultsKey = "notch.language"

    static func stored(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:))
            ?? preferred(Locale.preferredLanguages)
    }

    static func preferred(_ languages: [String]) -> Self {
        for identifier in languages {
            switch Locale(identifier: identifier).language.languageCode?.identifier {
            case "zh": return .simplifiedChinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    // AppKit menu titles and delivered notifications don't inherit SwiftUI's locale.
    func string(_ key: String, in bundle: Bundle = .main) -> String {
        guard self != .english, let url = bundle.url(forResource: rawValue, withExtension: "lproj"),
              let localized = Bundle(url: url) else { return key }
        return localized.localizedString(forKey: key, value: key, table: nil)
    }
}
