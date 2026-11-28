import Foundation
import OffstageProtocol

enum AppLanguage: String, CaseIterable {
    case system, english, simplifiedChinese

    private static let key = "interfaceLanguage"

    func title(in language: Self) -> String {
        switch self {
        case .system: language.text("Follow System", "跟随系统")
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }

    static func selected(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
    }

    func tag(preferred: [String] = Locale.preferredLanguages) -> String {
        switch self {
        case .english: return "en"
        case .simplifiedChinese: return "zh-Hans"
        case .system:
            return Bundle.preferredLocalizations(from: ["en", "zh-Hans"], forPreferences: preferred).first ?? "en"
        }
    }

    func text(_ english: String, _ chinese: @autoclosure () -> String) -> String {
        tag() == "zh-Hans" ? chinese() : english
    }
}

func ui(_ english: String, _ chinese: @autoclosure () -> String) -> String {
    AppLanguage.selected().text(english, chinese())
}

func uiMessage(_ error: any Error) -> String {
    if let error = error as? OffstageError, let chinese = error.simplifiedChinese {
        return ui(error.message, chinese)
    }
    if let error = error as? OffstageError { return error.message }
    return AppLanguage.selected().tag() == "zh-Hans" ? error.localizedDescription : OffstageError.systemMessage(error)
}
