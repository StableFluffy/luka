import Foundation
import LukaCore
import Observation

/// The live side of a session: the Soniox streams, pausing when it goes quiet, and finding the
/// key's region. Audio comes in through `heard(_:level:)` from whatever captures it; what Soniox
/// says goes into `transcript`.
///
/// The Mac app and the iOS app each run one.
@MainActor
@Observable
public final class ListeningEngine {
    public enum Status: Equatable, Sendable {
        case idle, connecting, live, paused, reconnecting
        /// Paused by itself because it went quiet; capture keeps running locally to notice sound again.
        case standby
        case error(String)
    }

    public enum KeyState: Equatable, Sendable {
        case idle, checking, invalid, unreachable
    }

    public private(set) var status: Status = .idle {
        didSet { if status != oldValue { onStatusChange(status) } }
    }
    public private(set) var level: Float = 0
    public private(set) var startedAt: Date?
    public private(set) var keyState: KeyState = .idle

    /// The session audio goes into.
    public var transcript: Transcript

    public var apiKey: String {
        didSet {
            if apiKey != oldValue {
                keyGeneration += 1
                checkKey(after: .milliseconds(600))
            }
        }
    }
    /// Where the key's Soniox project lives. Found from the key, never chosen.
    public private(set) var region: SonioxRegion {
        didSet {
            onRegionChange(region)
            if region != oldValue { settingsChanged() }
        }
    }
    public var pausesWhenQuiet: Bool {
        didSet {
            quiet.reset()
            if !pausesWhenQuiet, status == .standby { wake() }
        }
    }

    /// The languages and context to open streams with, read whenever a stream opens.
    @ObservationIgnored public var config: @MainActor () -> SessionConfig = {
        SessionConfig(mode: .transcribe, source: nil, target: "en", languageA: "en", languageB: "ko", context: "")
    }
    /// Starts whatever feeds `heard(_:level:)`. A failure ends listening with its message.
    @ObservationIgnored public var startCapture: @MainActor () async throws -> Void = {}
    @ObservationIgnored public var stopCapture: @MainActor () -> Void = {}
    @ObservationIgnored public var onStatusChange: @MainActor (Status) -> Void = { _ in }
    @ObservationIgnored public var onRegionChange: @MainActor (SonioxRegion) -> Void = { _ in }
    /// A short message for the person, such as a missing key.
    @ObservationIgnored public var onNotice: @MainActor (String) -> Void = { _ in }

    @ObservationIgnored public let client = SonioxStreams()
    @ObservationIgnored private var idleDisconnect: DispatchWorkItem?
    @ObservationIgnored private var quiet: QuietGate
    /// The last 2 s heard during standby, sent on waking so the first words aren't lost.
    @ObservationIgnored private var preroll: [Data] = []
    /// Invalidates in-flight `startCapture()` tasks if listening pauses, stops, fails, or restarts.
    @ObservationIgnored private var captureGeneration = 0

    /// `region` is the one found for this key before, or nil to look it up now.
    public init(apiKey: String, region: SonioxRegion?, pausesWhenQuiet: Bool, quietSeconds: Int = 180,
                transcript: Transcript = Transcript()) {
        self.apiKey = apiKey
        self.region = region ?? .us
        self.pausesWhenQuiet = pausesWhenQuiet
        self.transcript = transcript
        quiet = QuietGate(sleepAfterSeconds: quietSeconds)

        client.onEvent = { [weak self] lane, event in
            if lane == 0 { self?.handle(event) } else { self?.handleTranslation(event, lane: lane) }
        }
        client.carryover = { [weak self] in self?.transcript.recentContext() }
        if hasKey, region == nil { checkKey(after: .zero) }
    }

    public var hasKey: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var isListening: Bool { [.live, .connecting, .reconnecting, .standby].contains(status) }

    // MARK: Listening

    public func toggle() {
        if isListening { pause() } else { start() }
    }

    public func start() {
        guard hasKey else {
            onNotice(tr("Add your Soniox API key in Settings first."))
            return
        }
        idleDisconnect?.cancel()
        quiet.reset()
        preroll.removeAll()
        retriedRegion = false
        captureGeneration += 1
        let gen = captureGeneration
        if !client.isOpen {
            status = .connecting
            connectStream()
        } else {
            status = .live
        }
        if startedAt == nil { startedAt = .now }
        transcript.markStarted()
        Task {
            do {
                try await startCapture()
                // Listening may have stopped or failed while capture was starting (e.g. during a permission prompt).
                if gen != captureGeneration || !isListening {
                    stopCapture()
                }
            } catch {
                guard gen == captureGeneration else { return }
                client.disconnect()
                level = 0
                startedAt = nil
                status = .error(error.localizedDescription)
            }
        }
    }

    public func pause() {
        captureGeneration += 1
        stopCapture()
        level = 0
        guard client.isOpen else {
            status = .idle
            return
        }
        client.send(audio: AudioMixer.silence(milliseconds: 300))
        client.finalize()
        status = .paused
        disconnectSoon()
    }

    /// Stops listening and closes the streams. Starting again continues the same transcript.
    public func stop() {
        captureGeneration += 1
        stopCapture()
        client.disconnect()
        idleDisconnect?.cancel()
        level = 0
        status = .idle
        startedAt = nil
        transcript.clearProvisional()
    }

    /// Capture broke after listening started, such as when switching inputs.
    public func captureFailed(_ error: Error) {
        captureGeneration += 1
        stopCapture()
        client.disconnect()
        level = 0
        startedAt = nil
        status = .error(error.localizedDescription)
    }

    /// Resets a displayed error back to `.idle` without touching an active session.
    public func clearError() {
        if case .error = status { status = .idle }
    }

    /// Soniox bills while a stream is open, so a pause keeps it only long enough for a quick resume.
    private func disconnectSoon() {
        idleDisconnect?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, [.paused, .standby].contains(self.status) else { return }
            self.client.disconnect()
        }
        idleDisconnect = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
    }

    /// A 100 ms chunk of 16 kHz mono s16le audio, and how loud it was (0…1).
    public func heard(_ data: Data, level: Float) {
        guard isListening else { return }
        self.level = level
        if findingRegion {
            // Held while the key's region is looked up, then sent, like waking from standby.
            preroll.append(data)
            if preroll.count > 50 { preroll.removeFirst() }
            return
        }
        guard pausesWhenQuiet else {
            client.send(audio: data)
            return
        }
        if status == .standby {
            preroll.append(data)
            if preroll.count > 20 { preroll.removeFirst() }
            if quiet.wake(level: level) { wake() }
            return
        }
        client.send(audio: data)
        if status == .live, quiet.listen(level: level) { standBy() }
    }

    private func standBy() {
        AudioLog.write("quiet for \(quiet.sleepAfter / 10) s: standby")
        client.finalize()
        status = .standby
        quiet.reset()
        disconnectSoon()
    }

    private func wake() {
        AudioLog.write("sound again: resuming")
        idleDisconnect?.cancel()
        quiet.reset()
        if client.isOpen {
            status = .live
        } else {
            status = .connecting
            connectStream()
        }
        preroll.forEach { client.send(audio: $0) }
        preroll.removeAll()
    }

    private func handle(_ event: SonioxClient.Event) {
        switch event {
        case .connected:
            transcript.beginStream()
            if status == .connecting || status == .reconnecting { status = .live }
        case .response(let response, let baseMs):
            if response.tokens.contains(where: { !$0.isMarker }) { quiet.heardSpeech() }
            transcript.ingest(response, baseMs: baseMs)
        case .reconnecting:
            if ![.paused, .standby].contains(status) { status = .reconnecting }
        case .failed(let error):
            fail(error)
        }
    }

    /// Events from three-way mode's extra streams, which only add translations.
    private func handleTranslation(_ event: SonioxClient.Event, lane: Int) {
        switch event {
        case .response(let response, let baseMs):
            transcript.ingestTranslation(response, lane: lane, baseMs: baseMs)
        case .failed(let error):
            fail(error)
        case .connected, .reconnecting:
            break
        }
    }

    private func fail(_ error: SonioxClient.SonioxError) {
        if error == .invalidKey {
            // Every stream reports the same rejection; the first one decides.
            if findingRegion { return }
            if !retriedRegion {
                retryInKeysRegion()
                return
            }
        }
        captureGeneration += 1
        stopCapture()
        client.disconnect()
        level = 0
        startedAt = nil
        status = .error(Self.message(for: error))
    }

    /// Languages or region changed: a live stream reopens with them.
    public func settingsChanged() {
        guard client.isOpen else { return }
        let resume = isListening
        client.disconnect()
        transcript.clearProvisional()
        // Standby wakes into a fresh stream with the new settings.
        if status == .standby { return }
        if resume {
            status = .connecting
            connectStream()
        } else {
            status = .idle
        }
    }

    // MARK: Key and region

    @ObservationIgnored private var keyCheck: Task<Void, Never>?
    /// The key `keyCheck` already covers, so saving a verified key doesn't check it again.
    @ObservationIgnored private var checkedKey: String?
    /// Invalidates in-flight `submitKey` calls if `apiKey` changes or a newer submission starts.
    @ObservationIgnored private var keyGeneration = 0
    @ObservationIgnored private var findingRegion = false
    @ObservationIgnored private var retriedRegion = false
    /// Verifies a key against Soniox; overridable in tests.
    @ObservationIgnored var verifyKey: @Sendable (String) async -> KeyCheck.Result = KeyCheck.run

    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Checks the key in every region and keeps the one that accepts it.
    private func checkKey(after delay: Duration) {
        let key = trimmedKey
        guard key != checkedKey else { return }
        keyCheck?.cancel()
        guard !key.isEmpty else {
            checkedKey = nil
            keyState = .idle
            keyCheck = nil
            return
        }
        keyState = .checking
        keyCheck = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let result = await verifyKey(key)
            guard !Task.isCancelled else { return }
            apply(result, for: key)
            keyCheck = nil
        }
    }

    private func apply(_ result: KeyCheck.Result, for key: String) {
        checkedKey = key
        retriedRegion = false
        AudioLog.write("key check: \(result)")
        switch result {
        case .region(let found):
            region = found
            keyState = .idle
        case .invalid:
            keyState = .invalid
        case .unreachable:
            keyState = .unreachable
        }
    }

    /// Checks a candidate key and keeps it unless Soniox rejects it.
    /// A rejected replacement leaves an existing saved key and its state untouched.
    public func submitKey(_ key: String) async -> KeyCheck.Result {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid }
        keyGeneration += 1
        let gen = keyGeneration
        let result = await verifyKey(trimmed)
        guard gen == keyGeneration else { return result }
        if result == .invalid {
            if trimmed == trimmedKey {
                keyCheck?.cancel()
                keyCheck = nil
                apply(result, for: trimmed)
            } else {
                AudioLog.write("key check: \(result)")
            }
            return result
        }
        keyCheck?.cancel()
        keyCheck = nil
        apply(result, for: trimmed)
        apiKey = trimmed
        return result
    }

    /// Opens the streams, after a key check in flight has settled the region.
    private func connectStream() {
        guard let pending = keyCheck else {
            client.connect(apiKey: trimmedKey, region: region, config: config())
            return
        }
        Task {
            await pending.value
            guard status == .connecting else { return }
            client.connect(apiKey: trimmedKey, region: region, config: config())
        }
    }

    /// A rejected key may belong to another region: look it up once and reconnect there.
    private func retryInKeysRegion() {
        findingRegion = true
        retriedRegion = true
        client.disconnect()
        status = .connecting
        let key = trimmedKey
        preroll.removeAll()
        Task {
            let result = await verifyKey(key)
            findingRegion = false
            guard status == .connecting, key == trimmedKey else { return }
            if case .region(let found) = result, found != region {
                AudioLog.write("key belongs to region \(found.rawValue): reconnecting")
                apply(result, for: key)
                connectStream()
                preroll.forEach { client.send(audio: $0) }
                preroll.removeAll()
                return
            }
            if result == .invalid { keyState = .invalid }
            fail(result == .unreachable ? .network(tr("Couldn’t reach Soniox.")) : .invalidKey)
        }
    }

    public static func message(for error: SonioxClient.SonioxError) -> String {
        switch error {
        case .invalidKey: tr("Soniox doesn’t recognize this API key. Check it in Settings.")
        case .noCredits: tr("Your Soniox account is out of credits.")
        case .rateLimited: tr("Soniox is rate limiting this key. Try again in a moment.")
        case .config(let m): String(format: tr("Soniox didn’t accept the settings: %@"), m)
        case .network(let m): String(format: tr("Connection lost: %@"), m)
        }
    }
}
