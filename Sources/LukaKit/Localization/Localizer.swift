import Foundation
import Observation

public enum UILanguage: String, CaseIterable, Sendable {
    case system, en, ko, zh, ja
}

/// Runtime-switchable UI language. Keys are the English strings.
@MainActor
@Observable
public final class Localizer {
    public static let shared = Localizer()

    public var language: UILanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "uiLanguage")
            Self.active = resolved
            // Lets the system's own menus and controls follow on the next launch.
            if language == .system {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([resolved == .zh ? "zh-Hans" : resolved.rawValue], forKey: "AppleLanguages")
            }
        }
    }

    nonisolated(unsafe) fileprivate static var active: UILanguage = .en

    private init() {
        language = UILanguage(rawValue: UserDefaults.standard.string(forKey: "uiLanguage") ?? "") ?? .system
        Self.active = resolved
    }

    public var resolved: UILanguage {
        if language != .system { return language }
        for id in Locale.preferredLanguages {
            let code = Locale(identifier: id).language.languageCode?.identifier
            if code == "ko" { return .ko }
            if code == "zh" { return .zh }
            if code == "ja" { return .ja }
            if code == "en" { return .en }
        }
        return .en
    }

    public var locale: Locale {
        switch resolved {
        case .ko: Locale(identifier: "ko")
        case .zh: Locale(identifier: "zh-Hans")
        case .ja: Locale(identifier: "ja")
        default: Locale(identifier: "en")
        }
    }

    public static func displayName(_ language: UILanguage) -> String {
        switch language {
        case .system: tr("System")
        case .en: "English"
        case .ko: "한국어"
        case .zh: "简体中文"
        case .ja: "日本語"
        }
    }
}

public func tr(_ key: String) -> String {
    switch Localizer.active {
    case .ko: Strings.ko[key] ?? key
    case .zh: Strings.zh[key] ?? key
    case .ja: Strings.ja[key] ?? key
    default: key
    }
}
