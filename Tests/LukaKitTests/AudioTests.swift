import Foundation
import Testing
@testable import LukaKit

@Suite struct AudioMixerTests {
    final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var _chunks: [Data] = []
        var chunks: [Data] { lock.withLock { _chunks } }
        func add(_ data: Data) { lock.withLock { _chunks.append(data) } }
    }

    private func samples(_ data: Data) -> [Int16] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }

    @Test func singleSourceComesOutIn100msChunks() {
        let mixer = AudioMixer()
        let sink = Sink()
        mixer.onChunk = { data, _ in sink.add(data) }
        mixer.reset(mixing: false)
        mixer.push([Int16](repeating: 100, count: 1_000), fromMic: true)
        #expect(sink.chunks.isEmpty)
        mixer.push([Int16](repeating: 100, count: 2_500), fromMic: true)
        #expect(sink.chunks.count == 2)
        #expect(sink.chunks.allSatisfy { $0.count == AudioMixer.chunk * 2 })
    }

    @Test func mixingAddsTheSourcesAndClips() {
        let mixer = AudioMixer()
        let sink = Sink()
        mixer.onChunk = { data, _ in sink.add(data) }
        mixer.reset(mixing: true)
        mixer.push([Int16](repeating: 30_000, count: 1_600), fromMic: false)
        #expect(sink.chunks.isEmpty)
        mixer.push([Int16](repeating: 10_000, count: 1_600), fromMic: true)
        #expect(sink.chunks.count == 1)
        #expect(samples(sink.chunks[0]).allSatisfy { $0 == Int16.max })
    }

    @Test func aStalledSourceIsPaddedWithSilence() {
        let mixer = AudioMixer()
        let sink = Sink()
        mixer.onChunk = { data, _ in sink.add(data) }
        mixer.reset(mixing: true)
        mixer.push([Int16](repeating: 500, count: 4_800), fromMic: false)
        #expect(sink.chunks.count == 1)
        #expect(samples(sink.chunks[0]).allSatisfy { $0 == 500 })
    }

    @Test func beginMixingKeepsWhatIsBuffered() {
        let mixer = AudioMixer()
        let sink = Sink()
        mixer.onChunk = { data, _ in sink.add(data) }
        mixer.reset(mixing: false)
        mixer.push([Int16](repeating: 7, count: 800), fromMic: false)
        mixer.beginMixing()
        #expect(mixer.isMixing)
        mixer.push([Int16](repeating: 7, count: 800), fromMic: false)
        mixer.push([Int16](repeating: 1, count: 1_600), fromMic: true)
        #expect(sink.chunks.count == 1)
        #expect(samples(sink.chunks[0]).allSatisfy { $0 == 8 })
    }

    @Test func levelMapsSilenceToZeroAndFullScaleToOne() {
        #expect(AudioMixer.level([Int16](repeating: 0, count: 100)) == 0)
        #expect(AudioMixer.level([Int16](repeating: .max, count: 100)) > 0.99)
    }
}
