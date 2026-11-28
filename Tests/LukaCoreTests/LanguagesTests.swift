import Foundation
import Testing
@testable import LukaCore

@Suite struct LanguagesTests {
    @Test func matchesLocalizedEnglishNativeAndCodeInKoreanLocale() {
        let ko = Locale(identifier: "ko")
        #expect(Languages.matches("en", query: "영어", in: ko))
        #expect(Languages.matches("en", query: "english", in: ko))
        #expect(Languages.matches("en", query: "EN", in: ko))
        #expect(Languages.matches("ja", query: "Japanese", in: ko))
        #expect(Languages.matches("ja", query: "일본", in: ko))
        #expect(Languages.matches("ja", query: "日本語", in: ko))
        #expect(Languages.matches("ja", query: "ja", in: ko))
        #expect(!Languages.matches("ja", query: "zzzzzz", in: ko))
    }

    @Test func matchesEnglishNamesInChineseLocale() {
        let zh = Locale(identifier: "zh-Hans")
        #expect(Languages.matches("en", query: "English", in: zh))
        #expect(Languages.matches("ja", query: "Japanese", in: zh))
        #expect(Languages.matches("ko", query: "한국어", in: zh))
        #expect(!Languages.matches("ko", query: "French", in: zh))
    }

    @Test func emptyOrWhitespaceQueryMatchesAll() {
        let en = Locale(identifier: "en")
        #expect(Languages.matches("ko", query: "", in: en))
        #expect(Languages.matches("ko", query: "   \n ", in: en))
    }
}
