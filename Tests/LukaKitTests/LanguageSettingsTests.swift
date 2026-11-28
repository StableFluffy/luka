import Foundation
import Testing
@testable import LukaKit

@Suite struct LanguageSettingsTests {
    @Test func roundTripsThroughDefaults() throws {
        let suite = "luka.tests.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }

        let fresh = LanguageSettings(from: d, preferred: "ko")
        #expect(fresh == LanguageSettings.defaults(preferred: "ko"))
        #expect(fresh.languageA == "en" && fresh.languageB == "ko" && fresh.languageC == "zh")

        var changed = fresh
        changed.mode = .threeWay
        changed.source = "ja"
        changed.context = "Quarterly review"
        changed.save(to: d)
        #expect(LanguageSettings(from: d, preferred: "en") == changed)
        #expect(changed.sessionConfig.source == "ja")
        #expect(LanguageSettings.defaults(preferred: "en").sessionConfig.source == nil)
    }
}
