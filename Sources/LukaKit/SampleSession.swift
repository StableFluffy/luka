import Foundation
import LukaCore

/// Builds an in-memory bilingual sample session so first-time users and reviewers can inspect
/// the transcript, speakers, full-screen captions, and Picture in Picture before adding an API key.
@MainActor
public enum SampleSession {
    private struct Entry {
        let speaker: String
        let originalLanguage: String
        let original: String
        let translationLanguage: String
        let translation: String
        let offsetSeconds: TimeInterval
    }

    public static func makeTranscript(language: UILanguage, now: Date = .now) -> Transcript {
        let start = now.addingTimeInterval(-120)
        let transcript = Transcript(title: title(for: language), createdAt: start)
        transcript.markStarted(at: start)
        transcript.beginStream()

        for entry in entries(for: language) {
            let at = start.addingTimeInterval(entry.offsetSeconds)
            transcript.ingest(SonioxResponse(tokens: [
                SonioxToken(text: entry.original, isFinal: true, speaker: entry.speaker,
                            language: entry.originalLanguage, translationStatus: "original"),
                SonioxToken(text: entry.translation, isFinal: true, speaker: entry.speaker,
                            language: entry.translationLanguage, translationStatus: "translation"),
                SonioxToken(text: "<end>", isFinal: true),
            ]), at: at)
        }

        let names = speakerNames(for: language)
        for speaker in transcript.visibleSpeakers where speaker.ordinal <= names.count {
            transcript.rename(speaker.id, to: names[speaker.ordinal - 1])
        }
        return transcript
    }

    private static func title(for language: UILanguage) -> String {
        switch language {
        case .ko: Strings.ko["Sample Session"] ?? "Sample Session"
        case .zh: Strings.zh["Sample Session"] ?? "Sample Session"
        case .ja: Strings.ja["Sample Session"] ?? "Sample Session"
        case .en, .system: "Sample Session"
        }
    }

    private static func speakerNames(for language: UILanguage) -> [String] {
        switch language {
        case .ko: ["Alex", "민아"]
        case .zh: ["Alex", "小琳"]
        case .ja: ["Alex", "美咲"]
        case .en, .system: ["Mina", "Alex"]
        }
    }

    private static func entries(for language: UILanguage) -> [Entry] {
        switch language {
        case .ko:
            return [
                Entry(
                    speaker: "1",
                    originalLanguage: "en",
                    original: "Thanks for meeting today. Let’s walk through the launch timeline together.",
                    translationLanguage: "ko",
                    translation: "오늘 만나 주셔서 감사합니다. 출시 일정을 함께 살펴보죠.",
                    offsetSeconds: 0
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "ko",
                    original: "좋습니다. 실시간 자막이랑 번역이 화자별로 구분돼서 보기가 훨씬 편하네요.",
                    translationLanguage: "en",
                    translation: "Sounds good. Having live captions and translations separated by speaker makes it much easier to follow.",
                    offsetSeconds: 24
                ),
                Entry(
                    speaker: "1",
                    originalLanguage: "en",
                    original: "You can also switch to full-screen captions or float them over other apps in Picture in Picture.",
                    translationLanguage: "ko",
                    translation: "전체 화면 자막으로 전환하거나 화면 속 화면(PiP)으로 다른 앱 위에 띄울 수도 있어요.",
                    offsetSeconds: 56
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "ko",
                    original: "화자 이름을 탭해서 바꾸거나, 대화가 끝나면 마크다운으로 바로 공유할 수 있는 점도 좋네요.",
                    translationLanguage: "en",
                    translation: "It’s also great that we can tap a speaker to rename them and share the transcript as Markdown afterwards.",
                    offsetSeconds: 88
                ),
            ]
        case .zh:
            return [
                Entry(
                    speaker: "1",
                    originalLanguage: "en",
                    original: "Thanks for meeting today. Let’s walk through the launch timeline together.",
                    translationLanguage: "zh",
                    translation: "感谢今天抽空见面，我们一起过一下发布时间表吧。",
                    offsetSeconds: 0
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "zh",
                    original: "好的，按说话人分开显示实时字幕和翻译，跟进讨论轻松多了。",
                    translationLanguage: "en",
                    translation: "Sounds good. Separating live captions and translations by speaker makes it much easier to follow.",
                    offsetSeconds: 24
                ),
                Entry(
                    speaker: "1",
                    originalLanguage: "en",
                    original: "You can also switch to full-screen captions or float them over other apps in Picture in Picture.",
                    translationLanguage: "zh",
                    translation: "你还可以切换到全屏字幕，或者用画中画把字幕悬浮在其他 App 上方。",
                    offsetSeconds: 56
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "zh",
                    original: "点一下说话人就能改名，结束后还能直接导出并分享文字记录。",
                    translationLanguage: "en",
                    translation: "And you can tap any speaker to rename them, then export and share the transcript afterwards.",
                    offsetSeconds: 88
                ),
            ]
        case .ja:
            return [
                Entry(
                    speaker: "1",
                    originalLanguage: "en",
                    original: "Thanks for meeting today. Let’s walk through the launch timeline together.",
                    translationLanguage: "ja",
                    translation: "本日はお時間をいただきありがとうございます。リリースのスケジュールを一緒に確認しましょう。",
                    offsetSeconds: 0
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "ja",
                    original: "はい、お願いします。リアルタイムの字幕と翻訳が話者ごとに分かれていて、とても追いやすいですね。",
                    translationLanguage: "en",
                    translation: "Sounds good. Having live captions and translations separated by speaker makes it much easier to follow.",
                    offsetSeconds: 24
                ),
                Entry(
                    speaker: "1",
                    originalLanguage: "en",
                    original: "You can also switch to full-screen captions or float them over other apps in Picture in Picture.",
                    translationLanguage: "ja",
                    translation: "全画面字幕に切り替えたり、ピクチャ・イン・ピクチャで他のアプリの上に表示したりすることもできますよ。",
                    offsetSeconds: 56
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "ja",
                    original: "話者の名前をタップして変更したり、終わったあとに文字起こしをそのまま共有できるのも便利ですね。",
                    translationLanguage: "en",
                    translation: "It’s also great that we can tap a speaker to rename them and share the transcript afterwards.",
                    offsetSeconds: 88
                ),
            ]
        case .en, .system:
            return [
                Entry(
                    speaker: "1",
                    originalLanguage: "ko",
                    original: "오늘 만나 주셔서 감사합니다. 출시 일정을 함께 살펴보죠.",
                    translationLanguage: "en",
                    translation: "Thanks for meeting today. Let’s walk through the launch timeline together.",
                    offsetSeconds: 0
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "en",
                    original: "Sounds good. Having live captions and translations separated by speaker makes it much easier to follow.",
                    translationLanguage: "ko",
                    translation: "좋습니다. 실시간 자막과 번역이 화자별로 구분돼서 따라가기 훨씬 편하네요.",
                    offsetSeconds: 24
                ),
                Entry(
                    speaker: "1",
                    originalLanguage: "ko",
                    original: "전체 화면 자막으로 보거나 화면 속 화면(PiP)으로 다른 앱 위에 띄울 수도 있어요.",
                    translationLanguage: "en",
                    translation: "You can also switch to full-screen captions or float them over other apps in Picture in Picture.",
                    offsetSeconds: 56
                ),
                Entry(
                    speaker: "2",
                    originalLanguage: "en",
                    original: "Tap any speaker name to rename or merge them, and copy or share the transcript when you’re done.",
                    translationLanguage: "ko",
                    translation: "화자 이름을 탭해 이름을 바꾸거나 합칠 수 있고, 끝나면 대화록을 복사하거나 공유할 수 있어요.",
                    offsetSeconds: 88
                ),
            ]
        }
    }
}
