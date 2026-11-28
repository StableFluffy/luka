import LukaKit
import SwiftUI

/// Big captions filling the screen, for reading across a table or holding up to someone.
/// Laid out like the Mac's caption strip: rows roll up line by line, newest at the bottom.
struct CaptionsScreen: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsControls = true
    @State private var pip = CaptionPiP.shared

    var body: some View {
        GeometryReader { geo in
            let metrics = CaptionMetrics(fontSize: model.captionFontSize)
            let transcript = model.transcript
            let names = transcript.visibleSpeakers.map { model.speakerName($0.id) }
            // A portrait phone can't spare a name gutter: a thin bar in the speaker's color marks turns instead.
            let narrow = geo.size.width < 500
            let gutter = names.isEmpty ? 0 : narrow ? Self.barWidth : CaptionLayout.labelWidth(names, metrics: metrics, limit: geo.size.width * 0.24)
            let padding = metrics.horizontalPadding
            let textWidth = geo.size.width - padding * 2 - (gutter > 0 ? gutter + metrics.gutterSpacing : 0) - 4
            let dual = model.captionShowsOriginal
            let rows = CaptionLayout.rows(
                CaptionLayout.blocks(from: transcript, dual: dual, limit: 24),
                width: textWidth, metrics: metrics, dual: dual,
                budget: geo.size.height - metrics.verticalPadding * 2,
                originalBelow: true,
                same: { a, b in a.map(transcript.canonical) == b.map(transcript.canonical) })

            ZStack(alignment: .bottomLeading) {
                if rows.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "captions.bubble").font(.system(size: 44))
                        Text(model.isListening ? tr("Listening…") : tr("Captions appear here when Luka is listening."))
                            .font(.title3.weight(.medium))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            CaptionRowView(row: row, metrics: metrics, gutter: gutter, bar: narrow)
                                .transition(.asymmetric(
                                    insertion: .offset(y: row.height * 0.6).combined(with: .opacity),
                                    removal: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .animation(.smooth(duration: 0.34), value: rows.map(\.id))
                    .animation(.smooth(duration: 0.25), value: gutter)
                }
            }
            .padding(.horizontal, padding)
            .padding(.vertical, metrics.verticalPadding)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
            .clipped()
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .contentShape(.rect)
        .onTapGesture { withAnimation(.smooth) { showsControls.toggle() } }
        .overlay(alignment: .top) {
            if showsControls { controls.transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(.hidden)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.smooth) { showsControls = false }
        }
    }

    private var controls: some View {
        @Bindable var model = model
        return HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 40, height: 40)
            }
            .accessibilityLabel(tr("Close"))
            Spacer()
            if CaptionPiP.isSupported {
                Button { pip.toggle() } label: {
                    Image(systemName: pip.isActive ? "pip.exit" : "pip.enter").frame(width: 40, height: 40)
                }
                .accessibilityLabel(tr("Captions over other apps"))
            }
            Button { model.captionShowsOriginal.toggle() } label: {
                Image(systemName: "text.quote").frame(width: 40, height: 40)
                    .foregroundStyle(model.captionShowsOriginal ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
            .accessibilityLabel(tr("Show Original"))
            Button {
                model.captionFontSize = max(PhoneModel.captionFontRange.lowerBound, model.captionFontSize - 4)
            } label: {
                Image(systemName: "textformat.size.smaller").frame(width: 40, height: 40)
            }
            .accessibilityLabel(tr("Smaller Text"))
            Button {
                model.captionFontSize = min(PhoneModel.captionFontRange.upperBound, model.captionFontSize + 4)
            } label: {
                Image(systemName: "textformat.size.larger").frame(width: 40, height: 40)
            }
            .accessibilityLabel(tr("Bigger Text"))
        }
        .font(.system(size: 17, weight: .semibold))
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: .capsule)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

extension CaptionsScreen {
    static let barWidth: CGFloat = 4
}

struct CaptionRowView: View {
    @Environment(PhoneModel.self) private var model
    let row: CaptionRow
    let metrics: CaptionMetrics
    let gutter: CGFloat
    /// A speaker-colored bar in place of names.
    var bar = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: gutter > 0 ? metrics.gutterSpacing : 0) {
            if bar {
                Rectangle()
                    .fill(row.speaker.map { model.speakerColor($0) } ?? .clear)
                    .frame(width: gutter, height: row.height)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - (row.height - metrics.lineHeight) / 2 - metrics.lineHeight * 0.25 }
            } else if gutter > 0 {
                Group {
                    if row.showsLabel, let speaker = row.speaker {
                        Text(model.speakerName(speaker))
                            .font(.system(size: metrics.labelFontSize, weight: .semibold))
                            .foregroundStyle(model.speakerColor(speaker))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text(verbatim: " ").font(.system(size: metrics.labelFontSize))
                    }
                }
                .frame(width: gutter, alignment: .trailing)
            }
            text
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: row.height, alignment: .center)
    }

    private var text: Text {
        let size = row.isOriginal ? metrics.originalFontSize : metrics.fontSize
        let solid = Text(row.solid).foregroundStyle(row.isOriginal ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        let faint = Text(row.faint).foregroundStyle(.tertiary)
        return Text("\(solid)\(faint)")
            .font(.system(size: size, weight: row.isOriginal ? .regular : .medium))
    }
}
