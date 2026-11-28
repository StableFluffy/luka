import Foundation
import LukaCore
import LukaKit

enum AudioSource: String, CaseIterable, Codable, Sendable {
    case system, microphone, both
}

/// Owns the capture devices and hands their samples to the mixer, which mixes them when both
/// are on and hands out 100 ms s16le chunks.
final class AudioPipeline: @unchecked Sendable {
    private let lock = NSLock()
    private let mixer = AudioMixer()
    private var systemCapture: SystemAudioCapture?
    private var micCapture: MicrophoneCapture?
    private var feed: FileFeed?

    /// Called on a capture thread.
    var onChunk: @Sendable (Data, Float) -> Void {
        get { mixer.onChunk }
        set { mixer.onChunk = newValue }
    }

    var isRunning: Bool { lock.withLock { systemCapture != nil || micCapture != nil || feed != nil } }

    func start(_ source: AudioSource, microphone: String?, feedFile: URL?) async throws {
        stop()
        mixer.reset(mixing: source == .both)
        AudioLog.write("capture start: \(source.rawValue)")
        if let feedFile {
            let feed = try FileFeed(url: feedFile) { [mixer] in mixer.push($0, fromMic: false) }
            lock.withLock { self.feed = feed }
            feed.start()
            return
        }
        if source != .system {
            guard await MicrophoneCapture.requestAccess() else { throw CaptureError.microphoneDenied }
            let capture = MicrophoneCapture(deviceUID: microphone) { [mixer] in mixer.push($0, fromMic: true) }
            try capture.start()
            lock.withLock { micCapture = capture }
        }
        if source != .microphone {
            let capture = SystemAudioCapture { [mixer] in mixer.push($0, fromMic: false) }
            do {
                try capture.start()
            } catch {
                stop()
                throw error
            }
            lock.withLock { systemCapture = capture }
        }
    }

    func stop() {
        let (s, m, f) = lock.withLock { () -> (SystemAudioCapture?, MicrophoneCapture?, FileFeed?) in
            defer { systemCapture = nil; micCapture = nil; feed = nil }
            return (systemCapture, micCapture, feed)
        }
        s?.stop()
        m?.stop()
        f?.stop()
    }

    static func silence(milliseconds: Int) -> Data {
        AudioMixer.silence(milliseconds: milliseconds)
    }
}

/// Streams a 16 kHz mono s16le file in real time. Used for demos and testing without permissions.
final class FileFeed: @unchecked Sendable {
    private let samples: [Int16]
    private let onSamples: @Sendable ([Int16]) -> Void
    private var timer: DispatchSourceTimer?
    private var offset = 0

    init(url: URL, onSamples: @escaping @Sendable ([Int16]) -> Void) throws {
        var data = try Data(contentsOf: url)
        if url.pathExtension.lowercased() == "wav", data.count > 44 { data = data.dropFirst(44) }
        samples = data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        self.onSamples = onSamples
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let end = min(self.offset + 1_600, self.samples.count)
            let slice = end > self.offset ? Array(self.samples[self.offset..<end]) : [Int16](repeating: 0, count: 1_600)
            self.offset = end
            self.onSamples(slice)
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}
