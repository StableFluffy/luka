@preconcurrency import AVFoundation
import LukaKit

/// Records the microphone through AVAudioEngine and hands out 16 kHz mono samples.
///
/// The session mixes with other audio, so Luka can listen while something else plays, and keeps
/// recording in the background. Interruptions (a phone call, Siri) and route changes (AirPods
/// connecting) stop the engine; it picks up again by itself once they're over.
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
    private var observers: [NSObjectProtocol] = []

    /// Called on an audio thread.
    var onSamples: @Sendable ([Int16]) -> Void = { _ in }

    /// Picture in Picture captions need the audio session to stay active after the microphone stops.
    var keepsSessionActive: Bool {
        get { lock.withLock { _keepsSessionActive } }
        set { lock.withLock { _keepsSessionActive = newValue } }
    }
    private var _keepsSessionActive = false

    static func requestAccess() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .undetermined: await AVAudioApplication.requestRecordPermission()
        default: false
        }
    }

    func start() async throws {
        guard await Self.requestAccess() else { throw CaptureError.denied }
        try lock.withLock {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker])
            try session.setActive(true)
            try startEngine()
            running = true
        }
        observe()
        AudioLog.write("microphone started: \(AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName ?? "?")")
    }

    func stop() {
        let wasRunning = lock.withLock {
            defer { running = false }
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            return running
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard wasRunning else { return }
        if !keepsSessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        AudioLog.write("microphone stopped")
    }

    /// Installs the tap in the input's current format and starts. Call with the lock held.
    private func startEngine() throws {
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

    private func restart(_ reason: String) {
        lock.withLock {
            guard running else { return }
            AudioLog.write("restarting microphone: \(reason)")
            engine.stop()
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try startEngine()
            } catch {
                AudioLog.write("microphone restart failed: \(error.localizedDescription)")
            }
        }
    }

    private func observe() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: nil) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                if type == .ended { self?.restart("interruption ended") } else { AudioLog.write("microphone interrupted") }
            },
            // A new input (AirPods, a wired headset) has its own format; the tap must follow it.
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] note in
                guard let self, note.object as? AVAudioEngine === self.lock.withLock({ self.engine }) else { return }
                self.restart("configuration changed")
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                // Every audio object is invalid after a reset; start over with a new engine.
                self.lock.withLock { self.engine = AVAudioEngine() }
                self.lock.withLock { () -> Void in
                    guard self.running else { return }
                    try? session.setCategory(.playAndRecord, mode: .default,
                                             options: [.mixWithOthers, .allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker])
                }
                self.restart("media services reset")
            },
        ]
    }
}
