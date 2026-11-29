import Foundation

/// Turns 16 kHz mono samples from one or two sources into the 100 ms s16le chunks Soniox gets.
/// Mixing lines the two sources up sample by sample; otherwise everything goes into one stream.
public final class AudioMixer: @unchecked Sendable {
    public static let chunk = 1_600
    /// When one source stalls this long, stop waiting for it and pad with silence.
    private static let maxSkew = 4_800

    private let lock = NSLock()
    private var system: [Int16] = []
    private var mic: [Int16] = []
    private var mixing = false
    private var startedAt = Date.distantPast
    private var heardSound = false

    /// Called on whichever thread pushed the samples.
    public var onChunk: @Sendable (Data, Float) -> Void = { _, _ in }

    public init() {}

    public var isMixing: Bool { lock.withLock { mixing } }

    /// Empties the buffers and starts over, mixing or not.
    public func reset(mixing: Bool) {
        lock.withLock {
            self.mixing = mixing
            system.removeAll()
            mic.removeAll()
            startedAt = .now
            heardSound = false
        }
    }

    /// Starts mixing without dropping what is already buffered. Used when a second source turns up late.
    public func beginMixing() {
        lock.withLock {
            guard !mixing else { return }
            mixing = true
            mic.removeAll()
        }
    }

    public func push(_ samples: [Int16], fromMic: Bool) {
        var out: [[Int16]] = []
        lock.withLock {
            if mixing {
                if fromMic { mic += samples } else { system += samples }
                while true {
                    let ready = min(mic.count, system.count)
                    let stalled = max(mic.count, system.count) >= Self.maxSkew
                    guard ready >= Self.chunk || stalled else { break }
                    let n = Self.chunk
                    var mixed = [Int16](repeating: 0, count: n)
                    for i in 0..<n {
                        let a = i < mic.count ? Int32(mic[i]) : 0
                        let b = i < system.count ? Int32(system[i]) : 0
                        mixed[i] = Int16(clamping: a + b)
                    }
                    mic.removeFirst(min(n, mic.count))
                    system.removeFirst(min(n, system.count))
                    out.append(mixed)
                }
            } else {
                system += samples
                while system.count >= Self.chunk {
                    out.append(Array(system.prefix(Self.chunk)))
                    system.removeFirst(Self.chunk)
                }
            }
        }
        for chunk in out {
            let level = Self.level(chunk)
            if level > 0.2, lock.withLock({ !heardSound }) {
                lock.withLock { heardSound = true }
                AudioLog.write(String(format: "first sound after %.2f s", Date.now.timeIntervalSince(lock.withLock { startedAt })))
            }
            onChunk(Self.encode(chunk), level)
        }
    }

    public static func silence(milliseconds: Int) -> Data {
        Data(count: 16 * milliseconds * 2)
    }

    static func encode(_ samples: [Int16]) -> Data {
        samples.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// 0…1, roughly perceptual: −60 dBFS maps to 0.
    public static func level(_ samples: [Int16]) -> Float {
        var sum: Float = 0
        for s in samples { let f = Float(s) / 32768; sum += f * f }
        let rms = (sum / Float(max(samples.count, 1))).squareRoot()
        let db = 20 * log10(max(rms, 1e-6))
        return max(0, min(1, (db + 60) / 60))
    }
}
