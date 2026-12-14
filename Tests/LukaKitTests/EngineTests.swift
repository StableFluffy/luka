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

    @Test func newlineOnlyKeyIsTreatedAsEmpty() {
        let engine = ListeningEngine(apiKey: " \n\t ", region: .us, pausesWhenQuiet: true)
        #expect(!engine.hasKey)
    }

    @Test func clearErrorOnlyResetsErrorStatus() {
        let engine = ListeningEngine(apiKey: "", region: .us, pausesWhenQuiet: true)
        engine.captureFailed(Broken())
        #expect(engine.status == .error("No input"))
        engine.clearError()
        #expect(engine.status == .idle)
    }

    @Test func invalidReplacementKeyPreservesSavedKeyAndState() async {
        let engine = ListeningEngine(apiKey: "valid-key", region: .us, pausesWhenQuiet: true)
        engine.verifyKey = { key in
            switch key {
            case "valid-key": .region(.jp)
            case "new-valid": .region(.eu)
            default: .invalid
            }
        }

        // Verify the initial key so region and checkedKey are established.
        let initial = await engine.submitKey("valid-key")
        #expect(initial == .region(.jp))
        #expect(engine.region == .jp)
        #expect(engine.keyState == .idle)

        // Submitting an invalid replacement must keep the saved key, its region, and its healthy keyState.
        let rejected = await engine.submitKey("  bad-key\n")
        #expect(rejected == .invalid)
        #expect(engine.apiKey == "valid-key")
        #expect(engine.hasKey)
        #expect(engine.region == .jp)
        #expect(engine.keyState == .idle)

        // Setting the rejected key directly afterwards must still trigger a check (proving checkedKey wasn't polluted).
        engine.apiKey = "bad-key"
        #expect(engine.keyState == .checking)

        // Submitting a valid replacement cancels the pending check and updates key, region, and state.
        let updated = await engine.submitKey("new-valid")
        #expect(updated == .region(.eu))
        #expect(engine.apiKey == "new-valid")
        #expect(engine.region == .eu)
        #expect(engine.keyState == .idle)
    }

    @Test func invalidKeyDuringFirstRunLeavesKeyStateIdle() async {
        let engine = ListeningEngine(apiKey: "", region: .us, pausesWhenQuiet: true)
        engine.verifyKey = { _ in .invalid }

        let result = await engine.submitKey("bad-key")
        #expect(result == .invalid)
        #expect(!engine.hasKey)
        #expect(engine.keyState == .idle)
    }

    @Test func resubmittingRevokedCurrentKeyMarksKeyInvalid() async {
        let engine = ListeningEngine(apiKey: "revoked-key", region: .us, pausesWhenQuiet: true)
        engine.verifyKey = { _ in .invalid }

        let result = await engine.submitKey("revoked-key")
        #expect(result == .invalid)
        #expect(engine.apiKey == "revoked-key")
        #expect(engine.keyState == .invalid)
    }

    @Test func emptySubmittedKeyIsRejectedWithoutNetworkCheck() async {
        let engine = ListeningEngine(apiKey: "valid-key", region: .us, pausesWhenQuiet: true)
        engine.verifyKey = { _ in
            Issue.record("verifyKey should not be called for empty input")
            return .unreachable
        }

        let result = await engine.submitKey(" \n\t ")
        #expect(result == .invalid)
        #expect(engine.apiKey == "valid-key")
        #expect(engine.keyState == .idle)
    }

    @Test func removingKeyDuringInFlightSubmitDoesNotResurrectKey() async {
        let engine = ListeningEngine(apiKey: "old-key", region: .us, pausesWhenQuiet: true)
        let (stream, continuation) = AsyncStream<KeyCheck.Result>.makeStream()
        engine.verifyKey = { _ in
            for await result in stream { return result }
            return .invalid
        }

        let submitTask = Task { await engine.submitKey("new-valid") }
        await Task.yield()

        // Simulate removeAPIKey() while the network check is in flight.
        engine.apiKey = ""
        #expect(!engine.hasKey)
        #expect(engine.keyState == .idle)

        continuation.yield(.region(.eu))
        continuation.finish()
        _ = await submitTask.value

        #expect(engine.apiKey.isEmpty)
        #expect(!engine.hasKey)
        #expect(engine.region == .us)
        #expect(engine.keyState == .idle)
    }

    @Test func supersededSubmitKeyDoesNotOverwriteNewerKey() async {
        let engine = ListeningEngine(apiKey: "old-key", region: .us, pausesWhenQuiet: true)
        let (stream, continuation) = AsyncStream<KeyCheck.Result>.makeStream()
        engine.verifyKey = { key in
            if key == "first-key" {
                for await result in stream { return result }
                return .invalid
            }
            return .region(.jp)
        }

        let firstTask = Task { await engine.submitKey("first-key") }
        await Task.yield()

        let secondResult = await engine.submitKey("second-key")
        #expect(secondResult == .region(.jp))
        #expect(engine.apiKey == "second-key")
        #expect(engine.region == .jp)

        continuation.yield(.region(.eu))
        continuation.finish()
        _ = await firstTask.value

        #expect(engine.apiKey == "second-key")
        #expect(engine.region == .jp)
        #expect(engine.keyState == .idle)
    }
}

@MainActor
@Suite struct CaptionLayoutTests {
    @Test func lastVisibleBlockMatchesRenderedLastRowSpeaker() {
        let speakerA = SpeakerID(epoch: 0, label: "1")
        let speakerB = SpeakerID(epoch: 0, label: "2")
        let blocks = [
            CaptionBlock(id: 0, speaker: speakerA, solid: "Hello there", faint: "", original: "Hello there", originalFaint: "", translated: false),
            CaptionBlock(id: 1, speaker: speakerB, solid: "", faint: "", original: "", originalFaint: "", translated: true),
        ]
        let metrics = CaptionMetrics(fontSize: 28)
        let rows = CaptionLayout.rows(blocks, width: 320, metrics: metrics, dual: false, budget: 300, originalBelow: true) { $0 == $1 }
        let lastVisible = blocks.last { $0.hasVisibleText(dual: false) }
        #expect(lastVisible?.speaker == speakerA)
        #expect(rows.last?.speaker == speakerA)

        // When a translated block only has original text, it is hidden in single-language mode but visible in dual mode.
        let untranslatedOnly = CaptionBlock(id: 2, speaker: speakerB, solid: "", faint: "", original: "Original", originalFaint: "", translated: true)
        #expect(!untranslatedOnly.hasVisibleText(dual: false))
        #expect(untranslatedOnly.hasVisibleText(dual: true))
    }
}

@MainActor
@Suite struct SampleSessionTests {
    @Test func buildsLocalizedSampleTranscriptWithSpeakersAndCaptions() {
        for language in UILanguage.allCases {
            let transcript = SampleSession.makeTranscript(language: language)
            #expect(transcript.hasStarted)
            #expect(!transcript.title.isEmpty)
            #expect(transcript.lines.count == 4)
            #expect(transcript.visibleSpeakers.count == 2)
            #expect(transcript.visibleSpeakers.allSatisfy { !$0.name.isEmpty })
            #expect(transcript.lines.allSatisfy { !$0.original.isEmpty && !$0.translatedText.isEmpty && $0.expectsTranslation })
            #expect(transcript.lines.allSatisfy { !$0.isOpen })

            // Verify speaker names match the language each speaker actually speaks.
            let firstSpeaker = transcript.speaker(transcript.lines[0].speaker)
            let secondSpeaker = transcript.speaker(transcript.lines[1].speaker)
            switch language {
            case .ko:
                #expect(firstSpeaker?.name == "Alex")
                #expect(secondSpeaker?.name == "민아")
                #expect(transcript.lines[0].language == "en")
                #expect(transcript.lines[1].language == "ko")
            case .zh:
                #expect(firstSpeaker?.name == "Alex")
                #expect(secondSpeaker?.name == "小琳")
                #expect(transcript.lines[0].language == "en")
                #expect(transcript.lines[1].language == "zh")
            case .ja:
                #expect(firstSpeaker?.name == "Alex")
                #expect(secondSpeaker?.name == "美咲")
                #expect(transcript.lines[0].language == "en")
                #expect(transcript.lines[1].language == "ja")
            case .en, .system:
                #expect(firstSpeaker?.name == "Mina")
                #expect(secondSpeaker?.name == "Alex")
                #expect(transcript.lines[0].language == "ko")
                #expect(transcript.lines[1].language == "en")
            }

            let metrics = CaptionMetrics(fontSize: 32)
            let blocks = CaptionLayout.blocks(from: transcript, dual: true)
            let rows = CaptionLayout.rows(blocks, width: 340, metrics: metrics, dual: true, budget: 480, originalBelow: true) {
                $0.map(transcript.canonical) == $1.map(transcript.canonical)
            }
            #expect(!rows.isEmpty)
        }
    }
}

@MainActor
@Suite struct SessionStoreTests {
    @Test func deletingLastLineOfSavedSessionPersistsAcrossReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("luka-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SessionStore(base: dir)
        let empty = Transcript()
        store.save(empty)
        #expect(store.summaries.isEmpty)
        #expect(!store.isSaved(empty.id))

        let session = Transcript()
        #expect(!store.isSaved(session.id))
        session.ingest(SonioxResponse(tokens: [SonioxToken(text: "Hello", isFinal: true)]))
        store.save(session)
        #expect(store.summaries.count == 1)
        #expect(store.summaries[0].preview == "Hello")
        #expect(store.isSaved(session.id))

        let id = try #require(session.lines.first?.id)
        session.delete(line: id)
        store.save(session)
        #expect(store.summaries.count == 1)
        #expect(store.summaries[0].preview.isEmpty)
        #expect(store.isSaved(session.id))

        let reloaded = SessionStore(base: dir)
        let loaded = try #require(reloaded.transcript(session.id))
        #expect(loaded.lines.isEmpty)
        #expect(loaded.hasStarted)
        #expect(reloaded.isSaved(session.id))

        let originalCreatedAt = loaded.createdAt
        loaded.markStarted(at: originalCreatedAt.addingTimeInterval(3600))
        #expect(loaded.createdAt == originalCreatedAt)

        reloaded.delete(session.id)
        #expect(!reloaded.isSaved(session.id))
    }
}

@Suite struct StringsTests {
    /// A repeated key in any table crashes on first use, so load all of them here.
    @Test func everyLocalizedTableHasMatchingNonEmptyKeys() {
        #expect(Set(Strings.ko.keys) == Set(Strings.zh.keys))
        #expect(Set(Strings.ko.keys) == Set(Strings.ja.keys))
        #expect(Strings.ko.values.allSatisfy { !$0.isEmpty })
        #expect(Strings.zh.values.allSatisfy { !$0.isEmpty })
        #expect(Strings.ja.values.allSatisfy { !$0.isEmpty })
    }

    @Test func formatStringsKeepTheirPlaceholders() {
        let allKeys = Set(Strings.ko.keys).union(Strings.zh.keys).union(Strings.ja.keys)
        for key in allKeys {
            for placeholder in ["%@", "%d"] where key.contains(placeholder) {
                #expect(Strings.ko[key]?.contains(placeholder) == true, "ko: \(key)")
                #expect(Strings.zh[key]?.contains(placeholder) == true, "zh: \(key)")
                #expect(Strings.ja[key]?.contains(placeholder) == true, "ja: \(key)")
            }
        }
    }
}
