#if canImport(AppKit)
import AppKit
public typealias PlatformFont = NSFont
#else
import UIKit
public typealias PlatformFont = UIFont
#endif
import LukaCore

/// Captions render one SwiftUI row per visual line so they can roll up line by line,
/// like broadcast captions, instead of reflowing a clipped paragraph.
public struct CaptionRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let speaker: SpeakerID?
    public var showsLabel = false
    public let isOriginal: Bool
    public let solid: String
    public let faint: String
    public let height: CGFloat
}

public struct CaptionBlock: Equatable, Sendable {
    public let id: Int
    public let speaker: SpeakerID?
    public let solid: String
    public let faint: String
    public let original: String
    public let originalFaint: String
    public let translated: Bool

    /// Whether this block produces at least one non-empty paragraph under the given `dual` setting.
    public func hasVisibleText(dual: Bool) -> Bool {
        if dual && translated {
            return !solid.isEmpty || !original.isEmpty || !originalFaint.isEmpty
        }
        return !solid.isEmpty || !faint.isEmpty
    }
}

public struct CaptionMetrics: Equatable, Sendable {
    public let fontSize: CGFloat

    public init(fontSize: CGFloat) {
        self.fontSize = fontSize
    }

    public var font: PlatformFont { .systemFont(ofSize: fontSize, weight: .medium) }
    public var lineHeight: CGFloat { ceil(fontSize * 1.36) }
    public var originalFontSize: CGFloat { max(11, (fontSize * 0.62).rounded()) }
    public var originalFont: PlatformFont { .systemFont(ofSize: originalFontSize, weight: .regular) }
    public var originalLineHeight: CGFloat { ceil(originalFontSize * 1.4) }
    public var labelFontSize: CGFloat { max(10, (fontSize * 0.54).rounded()) }
    public var labelFont: PlatformFont { .systemFont(ofSize: labelFontSize, weight: .semibold) }
    public var horizontalPadding: CGFloat { max(14, fontSize * 0.75) }
    public var verticalPadding: CGFloat { max(8, fontSize * 0.42) }
    public var gutterSpacing: CGFloat { max(8, fontSize * 0.45) }

    public func height(lines: Int) -> CGFloat { CGFloat(lines) * lineHeight + verticalPadding * 2 }
}

@MainActor
public enum CaptionLayout {
    /// `language` limits translated lines to that one translation; a line spoken in it shows as said.
    public static func blocks(from transcript: Transcript, dual: Bool, language: String? = nil, limit: Int = 8) -> [CaptionBlock] {
        var blocks: [CaptionBlock] = []
        let provisional = transcript.provisional
        var provisionalPlaced = false
        let recent = transcript.lines.suffix(limit)
        for line in recent {
            let spokenInLanguage = language != nil && line.language == language
            let translated = line.expectsTranslation && !spokenInLanguage
            let solid = !translated ? line.original : language.map { line.translation(in: $0) ?? "" } ?? line.primary
            var faint = translated ? line.untranslatedTail : ""
            var originalFaint = ""
            if let p = provisional, line.id == recent.last?.id, line.isOpen,
               p.speaker.map(transcript.canonical) == line.speaker.map(transcript.canonical) || p.speaker == nil {
                faint = join(faint, p.text)
                originalFaint = p.text
                provisionalPlaced = true
            }
            blocks.append(CaptionBlock(
                id: line.id, speaker: line.speaker,
                solid: solid, faint: faint,
                original: line.original, originalFaint: originalFaint, translated: translated))
        }
        if let p = provisional, !provisionalPlaced {
            blocks.append(CaptionBlock(id: transcript.nextLineID, speaker: p.speaker, solid: "", faint: p.text,
                                       original: "", originalFaint: p.text, translated: true))
        }
        return blocks
    }

    /// `originalBelow` puts the original under its translation. Rows fill from the bottom, so the
    /// latest original then always fits; above, a long translation can push it out.
    public static func rows(_ blocks: [CaptionBlock], width: CGFloat, metrics: CaptionMetrics, dual: Bool, budget: CGFloat,
                     originalBelow: Bool = false, same: (SpeakerID?, SpeakerID?) -> Bool) -> [CaptionRow] {
        guard width > 20 else { return [] }
        var remaining = budget
        var visible: [[CaptionRow]] = []

        outer: for block in blocks.reversed() {
            var paragraphs: [(original: Bool, solid: String, faint: String)] = []
            if dual && block.translated {
                paragraphs.append((true, block.original, block.originalFaint))
                paragraphs.insert((false, block.solid, ""), at: originalBelow ? 0 : 1)
            } else {
                paragraphs.append((false, block.solid, block.faint))
            }
            var blockRows: [CaptionRow] = []
            var truncated = false
            for paragraph in paragraphs.reversed() {
                let font = paragraph.original ? metrics.originalFont : metrics.font
                let lh = paragraph.original ? metrics.originalLineHeight : metrics.lineHeight
                let text = join(paragraph.solid, paragraph.faint)
                guard !text.isEmpty else { continue }
                let solidLength = paragraph.faint.isEmpty ? text.count : (paragraph.solid.isEmpty ? 0 : paragraph.solid.count + 1)
                let lines = lineRanges(text, font: font, width: width)
                var taken: [CaptionRow] = []
                for (index, range) in lines.enumerated().reversed() {
                    guard remaining >= lh - 0.5 else { truncated = true; break }
                    remaining -= lh
                    let start = text.distance(from: text.startIndex, to: range.lowerBound)
                    let end = text.distance(from: text.startIndex, to: range.upperBound)
                    let cut = min(max(solidLength, start), end)
                    let solid = String(text[range.lowerBound..<text.index(text.startIndex, offsetBy: cut)])
                    let faint = String(text[text.index(text.startIndex, offsetBy: cut)..<range.upperBound])
                    taken.insert(CaptionRow(
                        id: "\(block.id).\(paragraph.original ? "o" : "t").\(index)",
                        speaker: block.speaker, isOriginal: paragraph.original,
                        solid: faint.isEmpty ? solid.trimmingLeadingWhitespace().trimmingTrailingWhitespace() : solid.trimmingLeadingWhitespace(),
                        faint: faint.trimmingTrailingWhitespace(), height: lh), at: 0)
                }
                blockRows.insert(contentsOf: taken, at: 0)
                if truncated { break }
            }
            if !blockRows.isEmpty { visible.insert(blockRows, at: 0) }
            if truncated { break outer }
        }

        var previous: SpeakerID?? = .none
        for i in visible.indices {
            let speaker = visible[i].first?.speaker
            if case .some(let p) = previous, same(p, speaker) {
            } else if speaker != nil {
                visible[i][0].showsLabel = true
            }
            previous = .some(speaker)
        }
        return visible.flatMap { $0 }
    }

    public static func lineRanges(_ text: String, font: PlatformFont, width: CGFloat) -> [Range<String.Index>] {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.lineBreakStrategy = .standard
        let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: style])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        var ranges: [Range<String.Index>] = []
        var glyph = 0
        while glyph < layout.numberOfGlyphs {
            var lineRange = NSRange()
            layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &lineRange)
            let chars = layout.characterRange(forGlyphRange: lineRange, actualGlyphRange: nil)
            if let r = Range(chars, in: text) { ranges.append(r) }
            glyph = NSMaxRange(lineRange)
        }
        return ranges
    }

    public static func labelWidth(_ names: [String], metrics: CaptionMetrics, limit: CGFloat) -> CGFloat {
        let widest = names.map { ($0 as NSString).size(withAttributes: [.font: metrics.labelFont]).width }.max() ?? 0
        return min(ceil(widest) + 2, limit)
    }

    private static func join(_ a: String, _ b: String) -> String {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }
}

extension String {
    public func trimmingLeadingWhitespace() -> String { String(drop(while: \.isWhitespace)) }
    public func trimmingTrailingWhitespace() -> String {
        var s = Substring(self)
        while s.last?.isWhitespace == true { s = s.dropLast() }
        return String(s)
    }
}
