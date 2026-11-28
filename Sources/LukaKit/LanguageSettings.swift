import Foundation
import LukaCore

/// The language settings, stored under the Mac app's keys.
public struct LanguageSettings: Equatable, Sendable {
    public var mode: TranslationMode
    /// Soniox code, or "auto".
    public var source: String
    public var target: String
    public var languageA: String
    public var languageB: String
    public var languageC: String
    public var context: String

    public init(mode: TranslationMode, source: String, target: String, languageA: String, languageB: String,
                languageC: String, context: String) {
        self.mode = mode
        self.source = source
        self.target = target
        self.languageA = languageA
        self.languageB = languageB
        self.languageC = languageC
        self.context = context
    }

    /// The defaults for a first launch, picked from the interface language.
    public static func defaults(preferred: String) -> LanguageSettings {
        let a = preferred == "en" ? "ko" : "en"
        let b = preferred
        return LanguageSettings(mode: .translate, source: "auto", target: preferred, languageA: a, languageB: b,
                                languageC: ["en", "ko", "zh"].first { $0 != a && $0 != b } ?? "ja", context: "")
    }

    public init(from d: UserDefaults, preferred: String) {
        let fallback = Self.defaults(preferred: preferred)
        mode = TranslationMode(rawValue: d.string(forKey: "mode") ?? "") ?? fallback.mode
        source = d.string(forKey: "source") ?? fallback.source
        target = d.string(forKey: "target") ?? fallback.target
        let a = d.string(forKey: "languageA") ?? fallback.languageA
        let b = d.string(forKey: "languageB") ?? fallback.languageB
        languageA = a
        languageB = b
        languageC = d.string(forKey: "languageC") ?? (["en", "ko", "zh"].first { $0 != a && $0 != b } ?? "ja")
        context = d.string(forKey: "context") ?? ""
    }

    public func save(to d: UserDefaults) {
        d.set(mode.rawValue, forKey: "mode")
        d.set(source, forKey: "source")
        d.set(target, forKey: "target")
        d.set(languageA, forKey: "languageA")
        d.set(languageB, forKey: "languageB")
        d.set(languageC, forKey: "languageC")
        d.set(context, forKey: "context")
    }

    public var sessionConfig: SessionConfig {
        SessionConfig(mode: mode, source: source == "auto" ? nil : source, target: target,
                      languageA: languageA, languageB: languageB, languageC: languageC, context: context)
    }
}
