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

    @Test func matchesLocalizedEnglishNativeAndCodeInJapaneseLocale() {
        let ja = Locale(identifier: "ja")
        #expect(Languages.matches("en", query: "英語", in: ja))
        #expect(Languages.matches("en", query: "English", in: ja))
        #expect(Languages.matches("ko", query: "韓国語", in: ja))
        #expect(Languages.matches("ko", query: "한국어", in: ja))
        #expect(Languages.matches("ja", query: "日本語", in: ja))
        #expect(Languages.matches("ja", query: "ja", in: ja))
        #expect(!Languages.matches("ja", query: "French", in: ja))
    }

    @Test func emptyOrWhitespaceQueryMatchesAll() {
        let en = Locale(identifier: "en")
        #expect(Languages.matches("ko", query: "", in: en))
        #expect(Languages.matches("ko", query: "   \n ", in: en))
    }

    @Test func matchesDiacriticInsensitiveNativeNames() {
        let ko = Locale(identifier: "ko")
        #expect(Languages.matches("fr", query: "francais", in: ko))
        #expect(Languages.matches("es", query: "espanol", in: ko))
        #expect(Languages.matches("vi", query: "tieng viet", in: ko))
        #expect(Languages.matches("ca", query: "catala", in: ko))
    }

    @Test func everySupportedLanguageMatchesItsCodeAndEnglishName() {
        let ko = Locale(identifier: "ko")
        let en = Locale(identifier: "en")
        for code in Languages.all {
            #expect(Languages.matches(code, query: code, in: ko), "code \(code) should match itself")
            #expect(Languages.matches(code, query: Languages.name(code, in: en), in: ko), "code \(code) should match English name")
        }
    }
}
