import Foundation
import Testing
@testable import LukaKit

@MainActor
@Suite struct ListeningEngineTests {
    private struct Broken: LocalizedError {
        var errorDescription: String? { "No input" }
    }

    @Test func startingWithoutAKeyOnlyAsksForOne() {
        let engine = ListeningEngine(apiKey: "  ", region: .us, pausesWhenQuiet: true)
        var notices: [String] = []
        engine.onNotice = { notices.append($0) }
        engine.start()
        #expect(notices.count == 1)
        #expect(engine.status == .idle)
        #expect(!engine.transcript.hasStarted)
    }

    @Test func stoppingStopsCapture() {
        let engine = ListeningEngine(apiKey: "", region: .us, pausesWhenQuiet: true)
        var stoppedCapture = false
        var statuses: [ListeningEngine.Status] = []
        engine.stopCapture = { stoppedCapture = true }
        engine.onStatusChange = { statuses.append($0) }
        engine.stop()
        #expect(stoppedCapture)
        // Already idle, so no status change is reported.
        #expect(statuses.isEmpty)
    }

    @Test func captureFailureBecomesTheStatus() {
        let engine = ListeningEngine(apiKey: "", region: .us, pausesWhenQuiet: true)
        var statuses: [ListeningEngine.Status] = []
        engine.onStatusChange = { statuses.append($0) }
        engine.captureFailed(Broken())
        #expect(engine.status == .error("No input"))
        #expect(statuses == [.error("No input")])
    }

    @Test func pausingWhileIdleStaysIdle() {
        let engine = ListeningEngine(apiKey: "", region: .us, pausesWhenQuiet: true)
        engine.pause()
        #expect(engine.status == .idle)
        #expect(engine.level == 0)
    }

    @Test func heardAudioIsIgnoredWhenNotListening() {
        let engine = ListeningEngine(apiKey: "", region: .us, pausesWhenQuiet: true)
        engine.heard(AudioMixer.silence(milliseconds: 100), level: 0.75)
        #expect(engine.level == 0)
        #expect(engine.status == .idle)
    }

    @Test func captureCompletingAfterStopImmediatelyStopsCapture() async {
        let engine = ListeningEngine(apiKey: "test-key", region: .us, pausesWhenQuiet: true)
        var stopCount = 0
        var resumeCapture: CheckedContinuation<Void, Never>?
        engine.startCapture = {
            await withCheckedContinuation { continuation in
                resumeCapture = continuation
            }
        }
        engine.stopCapture = { stopCount += 1 }

        engine.start()
        await Task.yield()
        #expect(engine.status == .connecting)

        engine.stop()
        #expect(engine.status == .idle)
        let stopsAfterStop = stopCount

        resumeCapture?.resume()
        await Task.yield()
        await Task.yield()

        #expect(engine.status == .idle)
        #expect(stopCount > stopsAfterStop)
    }

    @Test func staleCaptureErrorAfterStopDoesNotOverwriteIdle() async {
        let engine = ListeningEngine(apiKey: "test-key", region: .us, pausesWhenQuiet: true)
        var resumeCapture: CheckedContinuation<Void, Error>?
        engine.startCapture = {
            try await withCheckedThrowingContinuation { continuation in
                resumeCapture = continuation
            }
        }

        engine.start()
        await Task.yield()
        engine.stop()
        #expect(engine.status == .idle)

        resumeCapture?.resume(throwing: Broken())
        await Task.yield()
        await Task.yield()

        #expect(engine.status == .idle)
    }

    @Test func captureStartErrorClearsStartedAtAndLevel() async {
        let engine = ListeningEngine(apiKey: "test-key", region: .us, pausesWhenQuiet: true)
        engine.startCapture = { throw Broken() }

        engine.start()
        await Task.yield()
        await Task.yield()

        #expect(engine.status == .error("No input"))
        #expect(engine.startedAt == nil)
        #expect(engine.level == 0)
    }
}

@Suite struct StringsTests {
    /// A repeated key in either table crashes on first use, so load both here.
    @Test func everyKoreanKeyHasAChineseTranslation() {
        #expect(Set(Strings.ko.keys) == Set(Strings.zh.keys))
        #expect(Strings.ko.values.allSatisfy { !$0.isEmpty })
        #expect(Strings.zh.values.allSatisfy { !$0.isEmpty })
    }

    @Test func formatStringsKeepTheirPlaceholders() {
        for (key, value) in Strings.ko.merging(Strings.zh, uniquingKeysWith: { a, _ in a }) {
            for placeholder in ["%@", "%d"] where key.contains(placeholder) {
                #expect(Strings.ko[key]?.contains(placeholder) == true, "ko: \(key)")
                #expect(Strings.zh[key]?.contains(placeholder) == true, "zh: \(key)")
            }
            _ = value
        }
    }
}
