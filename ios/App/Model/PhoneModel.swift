import AVFoundation
import LukaKit
import Observation
import SwiftUI
import UIKit

/// Luka on iPhone and iPad: listens through the microphone.
///
/// iOS doesn't let apps hear phone or FaceTime calls; Luka for Mac does that, with calls taken on the Mac.
@MainActor
@Observable
final class PhoneModel {
    enum ErrorAction: Equatable {
        case openSystemSettings, openAppSettings, retry
    }

    let store = SessionStore()
    @ObservationIgnored let engine: ListeningEngine
    @ObservationIgnored let microphone = PhoneMicrophone()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var autosave: Timer?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var retryCaptureActivation = false
    /// The microphone's samples arrive on an audio thread in whatever block size the hardware
    /// likes; the mixer turns them into the 100 ms chunks the engine expects.
    @ObservationIgnored private let mixer = AudioMixer()

    /// The session listening goes into.
    private(set) var transcript: Transcript {
        get { engine.transcript }
        set { engine.transcript = newValue }
    }
    /// The session on screen.
    var selectedID: UUID?
    var notice: String?
    /// True while exploring the built-in sample session without an API key.
    var isPreviewing = false
    /// Tracks whether the current `.error` came from denied microphone access.
    private var lastErrorWasMicDenied = false
    /// In-memory sample transcript ID; kept out of disk persistence.
    @ObservationIgnored private var sampleSessionID: UUID?

    var isShowingCaptions = false {
        didSet { updateIdleTimer() }
    }

    var languages: LanguageSettings {
        didSet { languagesChanged(from: oldValue) }
    }
    var showsOriginal: Bool { didSet { defaults.set(showsOriginal, forKey: "transcriptShowsOriginal") } }
    var transcriptFontSize: Double { didSet { defaults.set(transcriptFontSize, forKey: "transcriptFontSize") } }
    var captionFontSize: Double { didSet { defaults.set(captionFontSize, forKey: "captionFontSize") } }
    var captionShowsOriginal: Bool { didSet { defaults.set(captionShowsOriginal, forKey: "captionShowsOriginal") } }
    /// In three-way mode, the one translation captions show; empty shows them all.
    var captionLanguage: String { didSet { defaults.set(captionLanguage, forKey: "captionLanguage") } }
    /// `captionLanguage` when it applies: three-way mode, and still one of its languages.
    var captionLanguageFilter: String? {
        languages.mode == .threeWay && languages.sessionConfig.threeWayLanguages.contains(captionLanguage) ? captionLanguage : nil
    }

    static let transcriptFontRange = 13.0...30.0
    static let captionFontRange = 20.0...72.0

    init() {
        _ = Localizer.shared
        let d = UserDefaults.standard
        engine = ListeningEngine(
            apiKey: Keychain.read() ?? ProcessInfo.processInfo.environment["SONIOX_API_KEY"] ?? "",
            region: SonioxRegion(rawValue: d.string(forKey: "region") ?? ""),
            pausesWhenQuiet: d.object(forKey: "pausesWhenQuiet") == nil ? true : d.bool(forKey: "pausesWhenQuiet"),
            quietSeconds: d.object(forKey: "quietSeconds") == nil ? 180 : d.integer(forKey: "quietSeconds"))
        languages = LanguageSettings(from: d, preferred: Localizer.shared.resolved.rawValue)
        showsOriginal = d.object(forKey: "transcriptShowsOriginal") as? Bool ?? true
        transcriptFontSize = d.object(forKey: "transcriptFontSize") as? Double ?? 17
        captionFontSize = d.object(forKey: "captionFontSize") as? Double ?? 34
        captionShowsOriginal = d.bool(forKey: "captionShowsOriginal")
        captionLanguage = d.string(forKey: "captionLanguage") ?? ""

        engine.config = { [weak self] in
            (self?.languages ?? LanguageSettings.defaults(preferred: "en")).sessionConfig
        }
        engine.startCapture = { [weak self] in
            guard let self else { return }
            let retry = self.retryCaptureActivation
            self.retryCaptureActivation = false
            do {
                try await self.microphone.start(retryActivation: retry)
            } catch let error as PhoneMicrophone.CaptureError where error == .denied {
                self.lastErrorWasMicDenied = true
                throw error
            }
        }
        engine.stopCapture = { [weak self] in self?.microphone.stop() }
        engine.onStatusChange = { [weak self] status in
            guard let self else { return }
            if case .error = status {} else { self.lastErrorWasMicDenied = false }
            self.updateIdleTimer()
            CaptionPiP.shared.statusChanged()
        }
        engine.onRegionChange = { [weak self] in self?.defaults.set($0.rawValue, forKey: "region") }
        engine.onNotice = { [weak self] in self?.show($0) }

        // The mixer is thread-safe: samples go in on the audio thread, in order.
        microphone.onSamples = { [mixer] samples in mixer.push(samples, fromMic: true) }
        microphone.onInterruptionBegan = { [weak self] in
            Task { @MainActor in
                guard let self, self.isListening else { return }
                // Only auto-resume if actively streaming; don't wake a silent standby session into a billed stream.
                self.resumeAfterInterruption = [.live, .connecting, .reconnecting].contains(self.status)
                self.engine.pause()
            }
        }
        microphone.onInterruptionEnded = { [weak self] in
            Task { @MainActor in
                guard let self, self.resumeAfterInterruption else { return }
                self.resumeAfterInterruption = false
                self.retryCaptureActivation = true
                self.startListening()
            }
        }
        microphone.onFailure = { [weak self] error in
            Task { @MainActor in
                self?.resumeAfterInterruption = false
                self?.engine.captureFailed(error)
            }
        }
        mixer.onChunk = { [weak self] data, level in
            Task { @MainActor in self?.engine.heard(data, level: level) }
        }

        // iOS ends apps in the background at will, so pick up last time's session if it has anything in it.
        if let id = d.string(forKey: "liveSession").flatMap(UUID.init(uuidString:)),
           let resumed = store.transcript(id), !resumed.lines.isEmpty {
            transcript = resumed
        }
        store.track(transcript)
        selectedID = transcript.id
        rememberLive()
        CaptionPiP.shared.model = self

        autosave = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveLive() }
        }
        #if DEBUG
        DebugLaunch.start(model: self)
        #endif
    }

    // MARK: State

    var hasKey: Bool { engine.hasKey }
    var keyState: ListeningEngine.KeyState { engine.keyState }
    var region: SonioxRegion { engine.region }

    var apiKey: String {
        get { engine.apiKey }
        set {
            Keychain.save(newValue)
            engine.apiKey = newValue
        }
    }

    var pausesWhenQuiet: Bool {
        get { engine.pausesWhenQuiet }
        set {
            defaults.set(newValue, forKey: "pausesWhenQuiet")
            engine.pausesWhenQuiet = newValue
        }
    }

    var status: ListeningEngine.Status { engine.status }
    var isListening: Bool { engine.isListening }
    var level: Float { engine.level }
    var startedAt: Date? { engine.startedAt }

    var errorAction: ErrorAction? {
        guard case .error = status else { return nil }
        if lastErrorWasMicDenied { return .openSystemSettings }
        if keyState == .invalid { return .openAppSettings }
        return .retry
    }

    var selectedTranscript: Transcript? {
        guard let id = selectedID else { return nil }
        return id == transcript.id ? transcript : store.transcript(id)
    }

    func isLive(_ t: Transcript) -> Bool { t.id == transcript.id }
    func isSample(_ t: Transcript) -> Bool { t.id == sampleSessionID }

    // MARK: Listening

    /// The Listen button: start, pause or resume.
    func toggleListening() {
        resumeAfterInterruption = false
        if engine.isListening {
            engine.pause()
        } else {
            startListening()
        }
    }

    func startListening() {
        resumeAfterInterruption = false
        lastErrorWasMicDenied = false
        mixer.reset(mixing: false)
        engine.start()
    }

    /// Stops listening and saves. Starting again continues the same session.
    func endSession() {
        resumeAfterInterruption = false
        engine.stop()
        save(transcript)
    }

    /// Saves the current session and opens a fresh one.
    func newSession() {
        guard !isPreviewing else {
            selectedID = transcript.id
            return
        }
        endSession()
        if transcript.hasStarted {
            transcript = Transcript()
            store.track(transcript)
        }
        selectedID = transcript.id
        rememberLive()
    }

    /// Makes an older session the live one and starts listening into it, matching Mac.
    func continueSession(_ t: Transcript) {
        if t.id != transcript.id {
            endSession()
            if transcript.id == sampleSessionID { sampleSessionID = nil }
            transcript = t
            store.track(t)
        }
        selectedID = t.id
        rememberLive()
        startListening()
    }

    func deleteSession(_ id: UUID) {
        if id == sampleSessionID {
            exitPreview()
            return
        }
        if id == transcript.id {
            endSession()
            transcript = Transcript()
            store.track(transcript)
            rememberLive()
        }
        store.delete(id)
        if selectedID == id { selectedID = transcript.id }
    }

    func startPreview() {
        let sample = SampleSession.makeTranscript(language: Localizer.shared.resolved)
        sampleSessionID = sample.id
        transcript = sample
        selectedID = sample.id
        isPreviewing = true
    }

    func refreshPreviewForLanguageChange() {
        guard isPreviewing, let id = sampleSessionID, transcript.id == id else { return }
        let wasSelected = selectedID == id
        let sample = SampleSession.makeTranscript(language: Localizer.shared.resolved)
        sampleSessionID = sample.id
        transcript = sample
        if wasSelected { selectedID = sample.id }
    }

    func exitPreview() {
        CaptionPiP.shared.stop()
        isPreviewing = false
        if transcript.id == sampleSessionID {
            sampleSessionID = nil
            restoreOrCreateLiveSession()
        }
    }

    func removeAPIKey() {
        CaptionPiP.shared.stop()
        endSession()
        isPreviewing = false
        if transcript.id == sampleSessionID {
            sampleSessionID = nil
            restoreOrCreateLiveSession()
        }
        apiKey = ""
    }

    func save(_ t: Transcript) {
        guard t.id != sampleSessionID else { return }
        store.save(t)
    }

    func saveLive() {
        save(transcript)
    }

    private func restoreOrCreateLiveSession() {
        if let id = defaults.string(forKey: "liveSession").flatMap(UUID.init(uuidString:)),
           let resumed = store.transcript(id), !resumed.lines.isEmpty {
            transcript = resumed
        } else {
            transcript = Transcript()
        }
        store.track(transcript)
        selectedID = transcript.id
        rememberLive()
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            saveLive()
        case .active:
            if lastErrorWasMicDenied, AVAudioApplication.shared.recordPermission == .granted {
                lastErrorWasMicDenied = false
                engine.clearError()
            }
        default:
            break
        }
    }

    private func rememberLive() {
        guard !isPreviewing, transcript.id != sampleSessionID else { return }
        defaults.set(transcript.id.uuidString, forKey: "liveSession")
    }

    private func updateIdleTimer() {
        // Keep the screen awake during full-screen captions or active listening; let it sleep when paused or quiet.
        let keepAwake = isShowingCaptions || [.live, .connecting, .reconnecting].contains(status)
        UIApplication.shared.isIdleTimerDisabled = keepAwake
    }

    // MARK: Settings

    private func languagesChanged(from old: LanguageSettings) {
        languages.save(to: defaults)
        var withoutContext = old
        withoutContext.context = languages.context
        // Context applies from the next session; everything else reopens the streams now.
        guard withoutContext != languages else { return }
        engine.settingsChanged()
    }

    func submitKey(_ key: String) async -> KeyCheck.Result {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = await engine.submitKey(trimmed)
        if result != .invalid, engine.apiKey == trimmed {
            Keychain.save(trimmed)
            engine.clearError()
            if isPreviewing {
                isPreviewing = false
                if transcript.id == sampleSessionID {
                    sampleSessionID = nil
                    restoreOrCreateLiveSession()
                }
            }
        }
        return result
    }

    // MARK: Presentation

    func show(_ message: String) {
        noticeTask?.cancel()
        withAnimation(.smooth) { notice = message }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth) { notice = nil }
        }
    }

    func title(_ t: Transcript) -> String {
        t.title.isEmpty ? Self.defaultTitle(t) : t.title
    }

    static func defaultTitle(_ t: Transcript) -> String {
        t.hasStarted ? defaultTitle(t.createdAt) : tr("New Session")
    }

    static func defaultTitle(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale))
    }

    func speakerName(_ id: SpeakerID?, in t: Transcript? = nil) -> String {
        guard let speaker = (t ?? transcript).speaker(id) else { return "" }
        return speaker.name.isEmpty ? String(format: tr("Speaker %d"), speaker.ordinal) : speaker.name
    }

    func speakerColor(_ id: SpeakerID?, in t: Transcript? = nil) -> Color {
        guard let s = (t ?? transcript).speaker(id) else { return .secondary }
        return SpeakerPalette.color(s.colorIndex)
    }

    func plainText(_ t: Transcript) -> String {
        t.plainText(name: { self.speakerName($0, in: t) }, includeOriginal: showsOriginal)
    }

    func markdown(_ t: Transcript) -> String {
        t.markdown(title: title(t), name: { self.speakerName($0, in: t) }, includeOriginal: true)
    }

    func copy(_ t: Transcript) {
        UIPasteboard.general.string = plainText(t)
        show(tr("Copied transcript"))
    }

    var languageSummary: String {
        let locale = Localizer.shared.locale
        let name = { (code: String) in Languages.name(code, in: locale) }
        let l = languages
        switch l.mode {
        case .translate: return "\(l.source == "auto" ? tr("Auto") : name(l.source)) → \(name(l.target))"
        case .twoWay: return "\(name(l.languageA)) ⇄ \(name(l.languageB))"
        case .threeWay: return l.sessionConfig.threeWayLanguages.map(name).joined(separator: " · ")
        case .transcribe: return l.source == "auto" ? tr("Transcribe") : name(l.source)
        }
    }
}

enum SpeakerPalette {
    static let colors: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .indigo, .mint]
    static func color(_ index: Int) -> Color { colors[index % colors.count] }
}

extension ListeningEngine.Status {
    var label: String {
        switch self {
        case .idle: tr("Ready")
        case .connecting: tr("Connecting…")
        case .live: tr("Listening")
        case .paused: tr("Paused")
        case .reconnecting: tr("Reconnecting…")
        case .standby: tr("Waiting for sound")
        case .error(let message): message
        }
    }

    var dotColor: Color {
        switch self {
        case .live: .red
        case .connecting, .reconnecting, .error: .orange
        case .standby, .paused, .idle: .secondary
        }
    }
}
