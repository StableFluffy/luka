@preconcurrency import AVKit
import CoreMedia
import LukaKit
import Observation
import UIKit

/// Captions in a Picture in Picture window, so they stay visible over other apps.
///
/// iOS has no floating windows for apps; Picture in Picture is the one surface that floats.
/// Caption rows are drawn into video frames and fed to a sample buffer layer whenever they change.
@MainActor
@Observable
final class CaptionPiP: NSObject {
    static let shared = CaptionPiP()
    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    private(set) var isActive = false
    @ObservationIgnored weak var model: PhoneModel?

    @ObservationIgnored private let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored private let host = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var possible: NSKeyValueObservation?
    @ObservationIgnored private var startTimeout: Task<Void, Never>?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var refresh: Timer?
    /// Thread-safe mirror of `!model.isListening` for `AVPictureInPictureSampleBufferPlaybackDelegate`.
    @ObservationIgnored nonisolated private let playbackLock = NSLock()
    @ObservationIgnored nonisolated(unsafe) private var _isPlaybackPaused = true
    /// What the last frame showed (including transcript revision for speaker rename/recolor), to skip redundant draws.
    @ObservationIgnored private var drawn: ([CaptionRow], String?, String?, Int)?

    /// Wide, like a caption strip. PiP keeps the frame's aspect ratio.
    private static let frameSize = CGSize(width: 1280, height: 480)
    private static let fontSize: CGFloat = 52

    override private init() {
        super.init()
        layer.videoGravity = .resizeAspect
        layer.frame = host.bounds
        host.layer.addSublayer(layer)
        host.alpha = 0.02
        host.isUserInteractionEnabled = false
    }

    func toggle() {
        if isActive {
            controller?.stopPictureInPicture()
        } else if isStarting {
            ended()
        } else {
            start()
        }
    }

    func stop() {
        if isActive {
            controller?.stopPictureInPicture()
        } else if isStarting {
            ended()
        }
    }

    /// Notifies PiP when listening pauses/resumes so the PiP play/pause button and status badge stay accurate.
    func statusChanged() {
        let paused = !(model?.isListening ?? false)
        playbackLock.withLock { _isPlaybackPaused = paused }
        controller?.invalidatePlaybackState()
        if isActive { render() }
    }

    /// Must follow a tap: App Review rejects Picture in Picture that starts on its own.
    private func start() {
        guard Self.isSupported else {
            model?.show(tr("Picture in Picture couldn’t start."))
            return
        }
        // Picture in Picture needs an active audio session; the microphone may already have one.
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord {
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
        try? session.setActive(true)
        model?.microphone.keepsSessionActive = true

        // The source layer has to be in a window for Picture in Picture to start.
        if host.window == nil, let window = Self.keyWindow {
            window.addSubview(host)
        }
        drawn = nil
        render()

        if controller == nil {
            let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
            let controller = AVPictureInPictureController(contentSource: source)
            controller.delegate = self
            controller.requiresLinearPlayback = true
            self.controller = controller
        }
        guard let controller else { return }
        isStarting = true
        let paused = !(model?.isListening ?? false)
        playbackLock.withLock { _isPlaybackPaused = paused }
        controller.invalidatePlaybackState()
        startTimeout?.cancel()
        if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        } else {
            // Becomes possible once the layer has a frame; start as soon as it does.
            possible = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] controller, _ in
                guard controller.isPictureInPicturePossible else { return }
                Task { @MainActor in
                    guard let self, self.isStarting else { return }
                    self.possible = nil
                    self.startTimeout?.cancel()
                    controller.startPictureInPicture()
                }
            }
            // Don't leave the audio session pinned open if PiP is disabled in system settings or unsupported at runtime.
            startTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled, !self.isActive else { return }
                self.ended()
                self.model?.show(tr("Picture in Picture couldn’t start."))
            }
        }
    }

    private func began() {
        isStarting = false
        isActive = true
        startTimeout?.cancel()
        startTimeout = nil
        refresh?.invalidate()
        refresh = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        }
        controller?.invalidatePlaybackState()
        AudioLog.write("caption PiP started")
    }

    private func ended() {
        isStarting = false
        isActive = false
        startTimeout?.cancel()
        startTimeout = nil
        refresh?.invalidate()
        refresh = nil
        possible = nil
        host.removeFromSuperview()
        model?.microphone.keepsSessionActive = false
        if model?.isListening != true {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        AudioLog.write("caption PiP stopped")
    }

    // MARK: Drawing

    private func render() {
        guard let model else { return }
        let transcript = model.transcript
        let metrics = CaptionMetrics(fontSize: Self.fontSize)
        let size = Self.frameSize
        let names = transcript.visibleSpeakers.map { model.speakerName($0.id) }
        let gutter = names.isEmpty ? 0 : CaptionLayout.labelWidth(names, metrics: metrics, limit: size.width * 0.22)
        let padding = metrics.horizontalPadding
        let textWidth = size.width - padding * 2 - (gutter > 0 ? gutter + metrics.gutterSpacing : 0) - 4
        let language = model.captionLanguageFilter
        let dual = model.captionShowsOriginal || language != nil
        let statusTag = Self.statusBadge(for: model.status)
        let topReserve: CGFloat = statusTag == nil ? 0 : 48
        let rows = CaptionLayout.rows(
            CaptionLayout.blocks(from: transcript, dual: dual, language: language, limit: 12),
            width: textWidth, metrics: metrics, dual: dual,
            budget: size.height - metrics.verticalPadding * 2 - topReserve,
            originalBelow: true,
            same: { a, b in a.map(transcript.canonical) == b.map(transcript.canonical) })
        let placeholder = rows.isEmpty ? (model.isListening ? tr("Listening…") : tr("Captions appear here when Luka is listening.")) : nil
        let renderer = layer.sampleBufferRenderer
        let needsFlush = renderer.status == .failed || renderer.requiresFlushToResumeDecoding
        let revision = transcript.revision
        if !needsFlush, let drawn, drawn.0 == rows, drawn.1 == placeholder, drawn.2 == statusTag, drawn.3 == revision { return }
        drawn = (rows, placeholder, statusTag, revision)
        guard let pixels = Self.draw(rows: rows, placeholder: placeholder, statusTag: statusTag, gutter: gutter,
                                     metrics: metrics, size: size,
                                     name: { model.speakerName($0) }, color: { UIColor(model.speakerColor($0)) }),
              let sample = Self.sampleBuffer(from: pixels) else { return }
        if needsFlush {
            renderer.flush()
        }
        renderer.enqueue(sample)
    }

    private static func statusBadge(for status: ListeningEngine.Status) -> String? {
        switch status {
        case .live, .idle: nil
        case .paused, .standby, .connecting, .reconnecting, .error: status.label
        }
    }

    private static func draw(rows: [CaptionRow], placeholder: String?, statusTag: String?, gutter: CGFloat,
                             metrics: CaptionMetrics, size: CGSize,
                             name: (SpeakerID) -> String, color: (SpeakerID) -> UIColor) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        guard CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, attributes, &buffer) == kCVReturnSuccess,
              let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }

        // UIKit draws top-down.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        UIColor.black.setFill()
        context.fill(CGRect(origin: .zero, size: size))

        let left = metrics.horizontalPadding
        if let statusTag {
            let badgeFont = UIFont.systemFont(ofSize: 26, weight: .semibold)
            let attr = NSAttributedString(string: statusTag, attributes: [
                .font: badgeFont, .foregroundColor: UIColor(white: 1, alpha: 0.72),
            ])
            let textSize = attr.size()
            let pillWidth = min(textSize.width + 32, size.width - left * 2)
            let pillRect = CGRect(x: left, y: 18, width: pillWidth, height: 40)
            let path = UIBezierPath(roundedRect: pillRect, cornerRadius: 20)
            UIColor(white: 1, alpha: 0.14).setFill()
            path.fill()
            attr.draw(with: CGRect(x: pillRect.minX + 16, y: pillRect.minY + (pillRect.height - textSize.height) / 2,
                                   width: pillRect.width - 32, height: textSize.height),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }

        if let placeholder {
            let font = UIFont.systemFont(ofSize: metrics.fontSize * 0.7, weight: .medium)
            let text = NSAttributedString(string: placeholder, attributes: [.font: font, .foregroundColor: UIColor(white: 1, alpha: 0.55)])
            let bounds = text.boundingRect(with: CGSize(width: size.width - left * 2, height: size.height), options: .usesLineFragmentOrigin, context: nil)
            text.draw(with: CGRect(x: left, y: (size.height - bounds.height) / 2, width: size.width - left * 2, height: bounds.height),
                      options: .usesLineFragmentOrigin, context: nil)
            return buffer
        }

        let textX = left + (gutter > 0 ? gutter + metrics.gutterSpacing : 0)
        var y = size.height - metrics.verticalPadding - rows.reduce(0) { $0 + $1.height }
        for row in rows {
            let font = row.isOriginal ? metrics.originalFont : metrics.font
            let baseY = y + (row.height - font.lineHeight) / 2
            if gutter > 0, row.showsLabel, let speaker = row.speaker {
                let label = NSAttributedString(string: name(speaker), attributes: [.font: metrics.labelFont, .foregroundColor: color(speaker)])
                let width = min(label.size().width, gutter)
                let labelY = baseY + font.ascender - metrics.labelFont.ascender
                label.draw(with: CGRect(x: left + gutter - width, y: labelY, width: width, height: metrics.labelFont.lineHeight),
                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
            let text = NSMutableAttributedString(string: row.solid, attributes: [
                .font: font, .foregroundColor: UIColor(white: 1, alpha: row.isOriginal ? 0.6 : 1),
            ])
            text.append(NSAttributedString(string: row.faint, attributes: [.font: font, .foregroundColor: UIColor(white: 1, alpha: 0.38)]))
            text.draw(at: CGPoint(x: textX, y: baseY))
            y += row.height
        }
        return buffer
    }

    private static func sampleBuffer(from pixels: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}

extension CaptionPiP: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor in began() }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor in ended() }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            AudioLog.write("caption PiP failed: \(message)")
            ended()
            model?.show(tr("Picture in Picture couldn’t start."))
        }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping @Sendable (Bool) -> Void
    ) {
        Task { @MainActor in
            if let model { model.selectedID = model.transcript.id }
            completionHandler(true)
        }
    }
}

/// Live captions: no timeline, nothing to skip; play/pause toggles listening right from the PiP window.
extension CaptionPiP: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
        Task { @MainActor in
            guard let model else { return }
            if playing, !model.hasKey {
                model.show(tr("Add your Soniox API key to start."))
                statusChanged()
                return
            }
            if playing != model.isListening {
                model.toggleListening()
            }
            statusChanged()
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
        playbackLock.withLock { _isPlaybackPaused }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                                completion completionHandler: @escaping @Sendable () -> Void) {
        completionHandler()
    }
}
