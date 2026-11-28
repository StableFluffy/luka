import LukaKit
import SwiftUI

/// Big captions filling the screen, for reading across a table or holding up to someone.
/// Laid out like the Mac's caption strip: rows roll up line by line, newest at the bottom.
struct CaptionsScreen: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsControls = true
    @State private var showsLanguages = false
    @State private var hideToken = 0
    @State private var pinchStartSize: Double?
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
            let language = model.captionLanguageFilter
            let dual = model.captionShowsOriginal || language != nil
            let rows = CaptionLayout.rows(
                CaptionLayout.blocks(from: transcript, dual: dual, language: language, limit: 24),
                width: textWidth, metrics: metrics, dual: dual,
                budget: geo.size.height - metrics.verticalPadding * 2,
                originalBelow: true,
                same: { a, b in a.map(transcript.canonical) == b.map(transcript.canonical) })

            ZStack(alignment: .bottomLeading) {
                if rows.isEmpty {
                    VStack(spacing: 16) {
                        if model.isListening {
                            ProgressView()
                                .controlSize(.large)
                            Text(model.status.label)
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "captions.bubble")
                                .font(.system(size: 44))
                                .foregroundStyle(.secondary)
                            Text(tr("Captions appear here when Luka is listening."))
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button {
                                model.startListening()
                                bumpAutoHide()
                            } label: {
                                Label(tr("Start Listening"), systemImage: "mic.fill")
                                    .font(.headline)
                                    .padding(.horizontal, 20)
                                    .frame(height: 46)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)
                            .lukaGlass(.regular.tint(.accentColor).interactive(), in: .capsule)
                            .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 24)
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
            .overlay(alignment: .topLeading) {
                if !showsControls {
                    statusOverlay(narrow: narrow, currentSpeaker: rows.last?.speaker)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
            }
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .contentShape(.rect)
        .onTapGesture {
            withAnimation(.smooth) { showsControls.toggle() }
            if showsControls { bumpAutoHide() }
        }
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchStartSize == nil { pinchStartSize = model.captionFontSize }
                    if let base = pinchStartSize {
                        let next = (base * value.magnification).rounded()
                        model.captionFontSize = min(max(next, PhoneModel.captionFontRange.lowerBound), PhoneModel.captionFontRange.upperBound)
                    }
                }
                .onEnded { _ in pinchStartSize = nil }
        )
        .overlay(alignment: .top) {
            if showsControls { controls.transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .sheet(isPresented: $showsLanguages) { LanguageSheet() }
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(.hidden)
        .task(id: hideToken) {
            guard showsControls, model.isListening, !showsLanguages else { return }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, showsControls, model.isListening, !showsLanguages else { return }
            withAnimation(.smooth) { showsControls = false }
        }
        .onChange(of: model.isListening) { _, listening in
            if !listening {
                withAnimation(.smooth) { showsControls = true }
            } else {
                bumpAutoHide()
            }
        }
        .onChange(of: showsLanguages) { _, open in
            if !open { bumpAutoHide() }
        }
    }

    @ViewBuilder
    private func statusOverlay(narrow: Bool, currentSpeaker: SpeakerID?) -> some View {
        HStack(spacing: 8) {
            if model.status != .idle {
                Circle()
                    .fill(model.status.dotColor)
                    .frame(width: 7, height: 7)
                    .opacity(model.status == .live ? Double(0.55 + 0.45 * model.level) : 0.85)
            }
            if narrow, let speaker = currentSpeaker {
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.speakerColor(speaker))
                        .frame(width: 6, height: 6)
                    Text(model.speakerName(speaker))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(model.speakerColor(speaker))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.1), in: .capsule)
            }
        }
    }

    private func bumpAutoHide() {
        hideToken += 1
    }

    private var controls: some View {
        @Bindable var model = model
        return HStack(spacing: 2) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 36, height: 36).contentShape(.circle)
            }
            .accessibilityLabel(tr("Close"))

            Button {
                model.toggleListening()
                bumpAutoHide()
            } label: {
                Image(systemName: model.isListening ? "pause.fill" : "mic.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(model.isListening ? Color.red : Color.accentColor, in: .circle)
                    .frame(width: 36, height: 36)
                    .contentShape(.circle)
            }
            .accessibilityLabel(model.isListening ? tr("Pause") : tr("Start Listening"))

            Spacer(minLength: 2)

            Button {
                showsLanguages = true
                bumpAutoHide()
            } label: {
                Image(systemName: model.languages.mode == .transcribe ? "text.quote" : "globe")
                    .frame(width: 36, height: 36).contentShape(.circle)
            }
            .accessibilityLabel(tr("Languages"))

            if model.languages.mode == .threeWay {
                Menu {
                    Picker(tr("Three-way translation"), selection: $model.captionLanguage) {
                        Text(tr("All")).tag("")
                        let codes = model.languages.sessionConfig.threeWayLanguages
                        ForEach(codes, id: \.self) {
                            Text(Languages.name($0, in: Localizer.shared.locale)).tag($0)
                        }
                    }
                } label: {
                    Text(model.captionLanguageFilter?.uppercased() ?? tr("All"))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(.white.opacity(0.14), in: .capsule)
                }
                .accessibilityLabel(tr("Three-way translation"))
            }

            if CaptionPiP.isSupported {
                Button {
                    pip.toggle()
                    bumpAutoHide()
                } label: {
                    Image(systemName: pip.isActive ? "pip.exit" : "pip.enter")
                        .frame(width: 36, height: 36).contentShape(.circle)
                }
                .accessibilityLabel(tr("Captions over other apps"))
            }

            Button {
                model.captionShowsOriginal.toggle()
                bumpAutoHide()
            } label: {
                Image(systemName: "text.quote").frame(width: 36, height: 36).contentShape(.circle)
                    .foregroundStyle(model.captionShowsOriginal ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
            .accessibilityLabel(tr("Show Original"))

            Button {
                model.captionFontSize = max(PhoneModel.captionFontRange.lowerBound, model.captionFontSize - 4)
                bumpAutoHide()
            } label: {
                Image(systemName: "textformat.size.smaller").frame(width: 36, height: 36).contentShape(.circle)
            }
            .accessibilityLabel(tr("Smaller Text"))

            Button {
                model.captionFontSize = min(PhoneModel.captionFontRange.upperBound, model.captionFontSize + 4)
                bumpAutoHide()
            } label: {
                Image(systemName: "textformat.size.larger").frame(width: 36, height: 36).contentShape(.circle)
            }
            .accessibilityLabel(tr("Bigger Text"))
        }
        .font(.system(size: 16, weight: .semibold))
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .lukaGlass(.regular, in: .capsule)
        .padding(.horizontal, 12)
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
        HStack(alignment: bar ? .center : .firstTextBaseline, spacing: gutter > 0 ? metrics.gutterSpacing : 0) {
            if bar {
                Capsule()
                    .fill(row.speaker.map { model.speakerColor($0) } ?? .clear)
                    .frame(width: gutter, height: max(8, row.height - 4))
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
