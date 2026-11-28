import AppKit
import LukaCore
import LukaKit
import SwiftUI

enum CaptionStyle: String, CaseIterable, Sendable {
    case glass, clear, dark
}

enum CaptionVisibility: String, CaseIterable, Sendable {
    /// Captions come and go with listening.
    case whileListening
    /// Captions stay where you left them; toggle by hand.
    case always
}

@MainActor
@Observable
final class AppModel {
    typealias Status = ListeningEngine.Status
    typealias KeyState = ListeningEngine.KeyState

    let store = SessionStore()
    /// Streams, standby and the key's region. Shared with the iOS app.
    @ObservationIgnored let engine: ListeningEngine
    /// The session audio goes into. Captions always show this one.
    private(set) var transcript: Transcript {
        get { engine.transcript }
        set { engine.transcript = newValue }
    }
    /// The session shown in the transcript window.
    var selectedID: UUID?
    @ObservationIgnored private var autosave: Timer?
    @ObservationIgnored var openTranscript: () -> Void = {}
    @ObservationIgnored var closeTranscript: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored let audio = AudioPipeline()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored let feedFile: URL?

    var status: Status { engine.status }
    var level: Float { engine.level }
    var startedAt: Date? { engine.startedAt }

    var apiKey: String {
        get { engine.apiKey }
        set {
            SecretStore.save(newValue)
            engine.apiKey = newValue
        }
    }
    /// Where the key's Soniox project lives. Found from the key, never chosen.
    var region: SonioxRegion { engine.region }

    var mode: TranslationMode { didSet { store(mode.rawValue, "mode"); engine.settingsChanged() } }
    /// Soniox code, or "auto".
    var source: String { didSet { store(source, "source"); engine.settingsChanged() } }
    var target: String { didSet { store(target, "target"); engine.settingsChanged() } }
    var languageA: String { didSet { store(languageA, "languageA"); engine.settingsChanged() } }
    var languageB: String { didSet { store(languageB, "languageB"); engine.settingsChanged() } }
    var languageC: String { didSet { store(languageC, "languageC"); engine.settingsChanged() } }
    var context: String { didSet { store(context, "context") } }
    var audioSource: AudioSource { didSet { store(audioSource.rawValue, "audioSource"); audioSourceChanged() } }
    /// Core Audio UID of the chosen input device; nil follows the system default.
    var microphone: String? {
        didSet {
            guard microphone != oldValue else { return }
            if let microphone { store(microphone, "microphone") } else { defaults.removeObject(forKey: "microphone") }
            if audioSource != .system { audioSourceChanged() }
        }
    }
    var pausesWhenQuiet: Bool {
        get { engine.pausesWhenQuiet }
        set {
            store(newValue, "pausesWhenQuiet")
            engine.pausesWhenQuiet = newValue
        }
    }

    var captionLines: Int { didSet { store(captionLines, "captionLines") } }
    var captionFontSize: Double { didSet { store(captionFontSize, "captionFontSize") } }
    var captionShowsOriginal: Bool { didSet { store(captionShowsOriginal, "captionShowsOriginal") } }
    /// In three-way mode, the one translation captions show; empty shows them all.
    var captionLanguage: String { didSet { store(captionLanguage, "captionLanguage") } }
    /// `captionLanguage` when it applies: three-way mode, and still one of its languages.
    var captionLanguageFilter: String? {
        mode == .threeWay && sessionConfig.threeWayLanguages.contains(captionLanguage) ? captionLanguage : nil
    }
    var captionStyle: CaptionStyle { didSet { store(captionStyle.rawValue, "captionStyle") } }
    var captionPinned: Bool { didSet { store(captionPinned, "captionPinned") } }
    var transcriptFontSize: Double { didSet { store(transcriptFontSize, "transcriptFontSize") } }
    var transcriptShowsOriginal: Bool { didSet { store(transcriptShowsOriginal, "transcriptShowsOriginal") } }
    var transcriptPinned: Bool { didSet { store(transcriptPinned, "transcriptPinned") } }
    var presenterFontSize: Double { didSet { store(presenterFontSize, "presenterFontSize") } }

    var showsInDock: Bool { didSet { store(showsInDock, "showsInDock"); applyActivationPolicy() } }
    var liquidGlass: Bool { didSet { store(liquidGlass, "liquidGlass") } }
    /// Liquid Glass needs macOS 26; before that, and when turned off, Luka draws system materials.
    var usesGlass: Bool { LukaGlassSupport.available && liquidGlass }

    var captionVisibility: CaptionVisibility {
        didSet {
            store(captionVisibility.rawValue, "captionVisibility")
            captionsHiddenByUser = false
            followStatusWithCaptions()
        }
    }
    private(set) var captionsVisible: Bool
    @ObservationIgnored private var captionsHiddenByUser = false
    @ObservationIgnored private var captionsAutoHide: DispatchWorkItem?
    var transcriptVisible = false
    var presenterVisible = false
    var locked = false
    var renaming: RenameRequest?
    var notice: String?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    static let captionLineRange = 1...6
    static let captionFontRange = 14.0...64.0
    static let transcriptFontRange = 11.0...28.0
    static let presenterFontRange = 20.0...96.0

    init() {
        let d = UserDefaults.standard
        let env = ProcessInfo.processInfo.environment
        engine = ListeningEngine(
            apiKey: SecretStore.read() ?? env["SONIOX_API_KEY"] ?? "",
            region: SonioxRegion(rawValue: d.string(forKey: "region") ?? ""),
            pausesWhenQuiet: d.object(forKey: "pausesWhenQuiet") == nil ? true : d.bool(forKey: "pausesWhenQuiet"),
            quietSeconds: d.object(forKey: "quietSeconds") == nil ? 180 : d.integer(forKey: "quietSeconds"))
        let preferred = Localizer.shared.resolved.rawValue
        mode = TranslationMode(rawValue: d.string(forKey: "mode") ?? "") ?? .translate
        source = d.string(forKey: "source") ?? "auto"
        target = d.string(forKey: "target") ?? preferred
        let a = d.string(forKey: "languageA") ?? (preferred == "en" ? "ko" : "en")
        let b = d.string(forKey: "languageB") ?? preferred
        languageA = a
        languageB = b
        languageC = d.string(forKey: "languageC") ?? (["en", "ko", "zh"].first { $0 != a && $0 != b } ?? "ja")
        context = d.string(forKey: "context") ?? ""
        audioSource = AudioSource(rawValue: d.string(forKey: "audioSource") ?? "") ?? .system
        microphone = d.string(forKey: "microphone")
        captionLines = d.object(forKey: "captionLines") as? Int ?? 2
        captionFontSize = d.object(forKey: "captionFontSize") as? Double ?? 24
        captionShowsOriginal = d.bool(forKey: "captionShowsOriginal")
        captionLanguage = d.string(forKey: "captionLanguage") ?? ""
        captionStyle = CaptionStyle(rawValue: d.string(forKey: "captionStyle") ?? "") ?? .glass
        captionPinned = d.object(forKey: "captionPinned") as? Bool ?? true
        transcriptFontSize = d.object(forKey: "transcriptFontSize") as? Double ?? 15
        transcriptShowsOriginal = d.object(forKey: "transcriptShowsOriginal") as? Bool ?? true
        transcriptPinned = d.bool(forKey: "transcriptPinned")
        presenterFontSize = d.object(forKey: "presenterFontSize") as? Double ?? 40
        showsInDock = d.object(forKey: "showsInDock") as? Bool ?? true
        liquidGlass = d.object(forKey: "liquidGlass") == nil ? true : d.bool(forKey: "liquidGlass")
        let visibility = CaptionVisibility(rawValue: d.string(forKey: "captionVisibility") ?? "") ?? .whileListening
        captionVisibility = visibility
        captionsVisible = visibility == .always ? d.object(forKey: "captionsVisible") as? Bool ?? true : false

        let args = ProcessInfo.processInfo.arguments
        feedFile = args.firstIndex(of: "--feed").flatMap { args.indices.contains($0 + 1) ? URL(fileURLWithPath: args[$0 + 1]) : nil }

        engine.config = { [weak self] in self?.sessionConfig ?? SessionConfig(mode: .transcribe, source: nil, target: "en", languageA: "en", languageB: "ko", context: "") }
        engine.startCapture = { [weak self] in
            guard let self else { return }
            try await audio.start(audioSource, microphone: microphone, feedFile: feedFile)
        }
        engine.stopCapture = { [weak self] in self?.audio.stop() }
        engine.onStatusChange = { [weak self] _ in self?.followStatusWithCaptions() }
        engine.onRegionChange = { [weak self] in self?.store($0.rawValue, "region") }
        engine.onNotice = { [weak self] in self?.show($0) }
        audio.onChunk = { [weak self] data, level in
            Task { @MainActor in self?.engine.heard(data, level: level) }
        }
        store.track(transcript)
        selectedID = transcript.id
        autosave = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveLive() }
        }
    }

    func applyActivationPolicy() {
        NSApp.setActivationPolicy(showsInDock ? .regular : .accessory)
    }

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }

    // MARK: Session

    var hasKey: Bool { engine.hasKey }
    var isListening: Bool { engine.isListening }

    var sessionConfig: SessionConfig {
        SessionConfig(mode: mode, source: source == "auto" ? nil : source, target: target,
                      languageA: languageA, languageB: languageB, languageC: languageC, context: context)
    }

    func toggleListening() {
        engine.toggle()
    }

    func start() {
        engine.start()
    }

    func pause() {
        engine.pause()
    }

    /// Saves the current session and opens a fresh one.
    func newSession(start startNow: Bool = false) {
        endSession()
        if transcript.hasStarted || transcript.id != selectedID {
            transcript = Transcript()
            store.track(transcript)
        }
        selectedID = transcript.id
        if startNow { start() }
    }

    /// Makes an older session the live one and starts listening into it.
    func continueSession(_ t: Transcript) {
        if t.id != transcript.id {
            endSession()
            transcript = t
        }
        selectedID = t.id
        start()
    }

    /// Stops listening and closes the stream. Starting again continues the same session.
    func endSession() {
        engine.stop()
        renaming = nil
        store.save(transcript)
    }

    func saveLive() {
        store.save(transcript)
    }

    var selectedTranscript: Transcript? {
        guard let id = selectedID else { return nil }
        return id == transcript.id ? transcript : store.transcript(id)
    }

    func isLive(_ t: Transcript) -> Bool { t.id == transcript.id }

    func deleteSession(_ id: UUID) {
        if id == transcript.id {
            endSession()
            transcript = Transcript()
            store.track(transcript)
        }
        store.delete(id)
        if selectedID == id { selectedID = transcript.id }
    }

    func title(_ t: Transcript) -> String {
        t.title.isEmpty ? Self.defaultTitle(t) : t.title
    }

    /// Until listening starts, a session has no meaningful time, so it is just "New Session".
    static func defaultTitle(_ t: Transcript) -> String {
        t.hasStarted ? defaultTitle(t.createdAt) : tr("New Session")
    }

    static func defaultTitle(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.shared.locale))
    }

    func copy(_ t: Transcript) {
        let text = t.plainText(name: { self.speakerName($0, in: t) }, includeOriginal: transcriptShowsOriginal)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        show(tr("Copied transcript"))
    }

    // MARK: Key

    var keyState: KeyState { engine.keyState }

    /// The first-run key field: keeps the key only if Soniox accepts it somewhere.
    func submitKey(_ key: String) async -> KeyCheck.Result {
        let result = await engine.submitKey(key)
        if result != .invalid { SecretStore.save(key) }
        return result
    }

    private func audioSourceChanged() {
        guard audio.isRunning else { return }
        Task {
            do {
                try await audio.start(audioSource, microphone: microphone, feedFile: feedFile)
            } catch {
                engine.captureFailed(error)
            }
        }
    }

    // MARK: Presentation

    func show(_ message: String) {
        noticeTask?.cancel()
        withAnimation(.smooth) { notice = message }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth) { notice = nil }
        }
    }

    func speakerName(_ id: SpeakerID?, in t: Transcript? = nil) -> String {
        guard let speaker = (t ?? transcript).speaker(id) else { return "" }
        return speaker.name.isEmpty ? String(format: tr("Speaker %d"), speaker.ordinal) : speaker.name
    }

    // MARK: Caption visibility

    /// The user showing or hiding captions by hand.
    func setCaptions(_ visible: Bool) {
        captionsAutoHide?.cancel()
        withAnimation(.smooth) { captionsVisible = visible }
        if captionVisibility == .always {
            store(visible, "captionsVisible")
        } else {
            // Hiding mid-session sticks until the next session.
            captionsHiddenByUser = !visible && status != .idle
        }
    }

    private func followStatusWithCaptions() {
        guard captionVisibility == .whileListening else { return }
        captionsAutoHide?.cancel()
        switch status {
        case .connecting, .live, .reconnecting:
            if !captionsHiddenByUser { captionsVisible = true }
        case .error:
            captionsVisible = true
        case .paused, .standby:
            hideCaptions(after: 60, unlessStatusChanges: status)
        case .idle:
            captionsHiddenByUser = false
            // Leave the last lines up long enough to finish reading them.
            hideCaptions(after: 4, unlessStatusChanges: .idle)
        }
    }

    private func hideCaptions(after seconds: Double, unlessStatusChanges expected: Status) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.status == expected, self.captionVisibility == .whileListening else { return }
            self.captionsVisible = false
        }
        captionsAutoHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func lock(_ on: Bool) {
        locked = on
        show(on ? tr("Captions locked · ⌃⌥L to unlock") : tr("Captions unlocked"))
    }

    func toggleTranscriptWindow() {
        if transcriptVisible && NSApp.isActive { closeTranscript() } else { openTranscript() }
    }

    func renameCurrentSpeaker() {
        guard let current = transcript.currentSpeaker else {
            show(tr("No one has spoken yet."))
            return
        }
        let transcriptIsKey = NSApp.keyWindow?.identifier?.rawValue.hasPrefix("transcript") == true
        NSApp.activate()
        renaming = RenameRequest(session: transcript.id, id: current, place: captionsVisible && !transcriptIsKey ? .caption : .transcript(turn: nil))
    }

    func adjustFontSize(_ delta: Double, captions: Bool, presenter: Bool = false) {
        if presenter {
            presenterFontSize = (presenterFontSize + delta * 4).clamped(to: Self.presenterFontRange)
        } else if captions {
            captionFontSize = (captionFontSize + delta * 2).clamped(to: Self.captionFontRange)
        } else {
            transcriptFontSize = (transcriptFontSize + delta).clamped(to: Self.transcriptFontRange)
        }
    }

    func adjustLines(_ delta: Int) {
        captionLines = (captionLines + delta).clamped(to: Self.captionLineRange)
    }

    var languageSummary: String {
        let locale = Localizer.shared.locale
        let name = { (code: String) in Languages.name(code, in: locale) }
        switch mode {
        case .translate: return "\(source == "auto" ? tr("Auto") : name(source)) → \(name(target))"
        case .twoWay: return "\(name(languageA)) ⇄ \(name(languageB))"
        case .threeWay: return sessionConfig.threeWayLanguages.map(name).joined(separator: " · ")
        case .transcribe: return source == "auto" ? tr("Transcribe") : name(source)
        }
    }

    func exportTranscript(_ t: Transcript? = nil) {
        guard let t = t ?? selectedTranscript else { return }
        let panel = NSSavePanel()
        let name = title(t).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        panel.nameFieldStringValue = "\(name).md"
        panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = t.markdown(title: title(t), name: { self.speakerName($0, in: t) }, includeOriginal: true)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            show(error.localizedDescription)
        }
    }
}

struct RenameRequest: Identifiable, Equatable {
    enum Place: Equatable {
        case caption
        /// `nil` means the speaker's latest turn.
        case transcript(turn: Int?)
    }
    let session: UUID
    let id: SpeakerID
    let place: Place
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
