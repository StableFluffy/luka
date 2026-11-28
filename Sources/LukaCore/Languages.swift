import Foundation

public enum Languages {
    /// Soniox real-time languages (stt-rt-v6), ISO 639-1.
    public static let all: [String] = [
        "af", "ar", "az", "be", "bg", "bn", "bs", "ca", "cs", "cy", "da", "de", "el", "en", "es", "et",
        "eu", "fa", "fi", "fr", "gl", "gu", "he", "hi", "hr", "hu", "id", "it", "ja", "kk", "kn", "ko",
        "lt", "lv", "mk", "ml", "mr", "ms", "nl", "no", "pa", "pl", "pt", "ro", "ru", "sk", "sl", "sq",
        "sr", "sv", "sw", "ta", "te", "th", "tl", "tr", "uk", "ur", "vi", "zh",
    ]

    public static let pinned = ["en", "ko", "zh", "ja"]
    private static let english = Locale(identifier: "en")

    /// Sort key that keeps translations in the same language order everywhere: pinned first, then by code.
    public static func rank(_ code: String?) -> String {
        guard let code else { return "~" }
        if let i = pinned.firstIndex(of: code) { return "0\(i)" }
        return "1" + code
    }

    public static func name(_ code: String, in locale: Locale) -> String {
        locale.localizedString(forLanguageCode: code).map { $0.capitalized(with: locale) } ?? code.uppercased()
    }

    /// Matches a language against a search query by display name, English name, native name, or ISO code.
    public static func matches(_ code: String, query: String, in locale: Locale) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return name(code, in: locale).localizedCaseInsensitiveContains(q)
            || name(code, in: english).localizedCaseInsensitiveContains(q)
            || name(code, in: Locale(identifier: code)).localizedCaseInsensitiveContains(q)
            || code.localizedCaseInsensitiveContains(q)
    }

    /// Pinned languages first, the rest alphabetically in the display locale.
    public static func ordered(in locale: Locale) -> [String] {
        let rest = all.filter { !pinned.contains($0) }
            .sorted { name($0, in: locale).compare(name($1, in: locale), locale: locale) == .orderedAscending }
        return pinned + rest
    }
}
