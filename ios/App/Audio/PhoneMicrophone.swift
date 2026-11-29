@preconcurrency import AVFoundation
import LukaKit

/// Records the microphone through AVAudioEngine and hands out 16 kHz mono samples.
///
/// The session mixes with other audio, so Luka can listen while something else plays, and keeps
/// recording in the background. Interruptions (a phone call, Siri) pause capture through the model
/// so Soniox doesn't bill during a call, and resume when the interruption ends; route changes
/// (AirPods connecting or disconnecting) restart the tap in the new format.
final class PhoneMicrophone: @unchecked Sendable {
    enum CaptureError: LocalizedError {
        case denied, noInput

        var errorDescription: String? {
            switch self {
            case .denied: tr("Microphone access is off. Turn it on in Settings › Luka.")
            case .noInput: tr("No microphone found.")
            }
        }
    }

    private let lock = NSLock()
    private var engine = AVAudioEngine()
    private var running = false
    private var interrupted = false
    private var captureObservers: [NSObjectProtocol] = []
    private var interruptionObserver: NSObjectProtocol?

    /// Called on an audio thread.
    var onSamples: @Sendable ([Int16]) -> Void = { _ in }
    var onInterruptionBegan: @Sendable () -> Void = {}
    var onInterruptionEnded: @Sendable () -> Void = {}
    var onFailure: @Sendable (Error) -> Void = { _ in }

    /// Picture in Picture captions need the audio session to stay active after the microphone stops.
    var keepsSessionActive: Bool {
        get { lock.withLock { _keepsSessionActive } }
        set { lock.withLock { _keepsSessionActive = newValue } }
    }
    private var _keepsSessionActive = false

    init() {
        let session = AVAudioSession.sharedInstance()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init)
            switch type {
            case .began:
                AudioLog.write("microphone interrupted")
                self.lock.withLock {
                    self.interrupted = true
                    if self.running {
                        self.engine.stop()
                        self.engine.inputNode.removeTap(onBus: 0)
                    }
                }
                self.onInterruptionBegan()
            case .ended:
                AudioLog.write("microphone interruption ended")
                self.lock.withLock { self.interrupted = false }
                self.onInterruptionEnded()
            default:
                break
            }
        }
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        captureObservers.forEach(NotificationCenter.default.removeObserver)
    }

    static func requestAccess() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .undetermined: await AVAudioApplication.requestRecordPermission()
        default: false
        }
    }

    func start(retryActivation: Bool = false) async throws {
        guard await Self.requestAccess() else { throw CaptureError.denied }
        // Right after a phone call ends, AVAudioSession activation can briefly fail while iOS hands audio back.
        let retryDelays: [Duration] = retryActivation ? [.milliseconds(350), .milliseconds(650)] : []
        for attempt in 0...retryDelays.count {
            try Task.checkCancellation()
            do {
                try startLocked()
                AudioLog.write("microphone started: \(AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName ?? "?")")
                return
            } catch let error as CaptureError {
                throw error
            } catch {
                guard attempt < retryDelays.count else { throw error }
                AudioLog.write("microphone start retrying after interruption: \(error.localizedDescription)")
                try await Task.sleep(for: retryDelays[attempt])
            }
        }
    }

    private func startLocked() throws {
        try lock.withLock {
            interrupted = false
            let session = AVAudioSession.sharedInstance()
            try configure(session)
            try session.setActive(true)
            do {
                try startEngine()
            } catch {
                if !_keepsSessionActive {
                    try? session.setActive(false, options: .notifyOthersOnDeactivation)
                }
                throw error
            }
            running = true
            observeCaptureLocked()
        }
    }

    func stop() {
        let (wasRunning, oldObservers, keepActive) = lock.withLock { () -> (Bool, [NSObjectProtocol], Bool) in
            let prev = running
            running = false
            interrupted = false
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            let obs = captureObservers
            captureObservers.removeAll()
            return (prev, obs, _keepsSessionActive)
        }
        oldObservers.forEach(NotificationCenter.default.removeObserver)
        guard wasRunning else { return }
        if !keepActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        AudioLog.write("microphone stopped")
    }

    private func configure(_ session: AVAudioSession) throws {
        try session.setCategory(
            .playAndRecord, mode: .default,
            options: [.mixWithOthers, .allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker])
    }

    /// Installs the tap in the input's current format and starts. Call with the lock held.
    private func startEngine() throws {
        if engine.isRunning { engine.stop() }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noInput }
        nonisolated(unsafe) let converter = PCMConverter()
        let onSamples = onSamples
        input.installTap(onBus: 0, bufferSize: 4_096, format: format) { buffer, _ in
            let samples = converter.convert(buffer)
            if !samples.isEmpty { onSamples(samples) }
        }
        engine.prepare()
        try engine.start()
    }

    private func restart(_ reason: String, resetEngine: Bool = false) {
        let failure: Error? = lock.withLock {
            guard running, !interrupted else { return nil }
            AudioLog.write("restarting microphone: \(reason)")
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            if resetEngine {
                engine = AVAudioEngine()
            }
            let session = AVAudioSession.sharedInstance()
            do {
                if resetEngine { try configure(session) }
                try session.setActive(true)
                try startEngine()
                return nil
            } catch {
                AudioLog.write("microphone restart failed: \(error.localizedDescription)")
                running = false
                return error
            }
        }
        if let failure {
            onFailure(failure)
        }
    }

    /// Must be called with `lock` held.
    private func observeCaptureLocked() {
        let center = NotificationCenter.default
        captureObservers.forEach(center.removeObserver)
        let session = AVAudioSession.sharedInstance()
        captureObservers = [
            // A new input (AirPods, a wired headset) has its own format; the tap must follow it.
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] note in
                guard let self, note.object as? AVAudioEngine === self.lock.withLock({ self.engine }) else { return }
                self.restart("configuration changed")
            },
            // AirPods or wired headset disconnecting can stop the engine before a configuration change fires.
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: nil) { [weak self] note in
                guard let self else { return }
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    .flatMap(AVAudioSession.RouteChangeReason.init)
                guard reason == .oldDeviceUnavailable || reason == .newDeviceAvailable else { return }
                let needsRestart = self.lock.withLock { self.running && !self.engine.isRunning }
                if needsRestart {
                    self.restart("route changed")
                }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: nil) { [weak self] _ in
                // Every audio object is invalid after a reset; start over with a new engine.
                self?.restart("media services reset", resetEngine: true)
            },
        ]
    }
}
