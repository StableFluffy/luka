#if DEBUG
import Foundation
import LukaKit

/// Launch arguments for checking the app without a microphone or Soniox. Debug builds only.
///
///     --replay <file.jsonl>   Play recorded Soniox responses (the test fixtures) into the live
///                             session, one every 150 ms.
///     --screen <name>         Open a screen at launch: captions, languages, settings, sessions, delete.
///     --listen                Start listening through the microphone, as the Listen button does.
///
/// With simctl: `xcrun simctl launch booted <bundle id> --replay /path/two_way.jsonl --screen captions`
@MainActor
enum DebugLaunch {
    static var screen: String? { value(after: "--screen") }
    private static var timer: Timer?

    static func start(model: PhoneModel) {
        if ProcessInfo.processInfo.arguments.contains("--preview") { model.startPreview() }
        if let path = value(after: "--replay") { replay(URL(fileURLWithPath: path), into: model.transcript) }
        if ProcessInfo.processInfo.arguments.contains("--listen") { model.toggleListening() }
    }

    private static func replay(_ fixture: URL, into transcript: Transcript) {
        guard let text = try? String(contentsOf: fixture, encoding: .utf8) else { return }
        var pending = text.split(separator: "\n").compactMap { try? SonioxResponse.decode(String($0)) }
        transcript.markStarted()
        transcript.beginStream()
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard !pending.isEmpty else {
                    transcript.clearProvisional()
                    timer?.invalidate()
                    return
                }
                transcript.ingest(pending.removeFirst())
            }
        }
    }

    private static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
    }
}
#endif
