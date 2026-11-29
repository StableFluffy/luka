import LukaKit
import SwiftUI

/// Big captions filling the screen, for reading across a table or holding up to someone.
/// Laid out like the Mac's caption strip: rows roll up line by line, newest at the bottom.
struct CaptionsScreen: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var localizer = Localizer.shared
    @State private var showsControls = true
    @State private var showsLanguages = false
    @State private var showsSettings = false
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
            let hasError: Bool = if case .error = model.status { true } else { false }
            let blocks = CaptionLayout.blocks(from: transcript, dual: dual, language: language, limit: 24)
            let lastVisible = blocks.last { $0.hasVisibleText(dual: dual) }
            let hasSpeakerBadge = narrow && !names.isEmpty && lastVisible?.speaker != nil
            let topReserve: CGFloat = (showsControls ? 64 : 12)
                + (hasSpeakerBadge || (!showsControls && model.status != .idle) ? 32 : 0)
                + (hasError && lastVisible != nil ? 64 : 0)
            let rows = CaptionLayout.rows(
                blocks,
                width: textWidth, metrics: metrics, dual: dual,
                budget: max(0, geo.size.height - metrics.verticalPadding * 2 - topReserve),
                originalBelow: true,
                same: { a, b in a.map(transcript.canonical) == b.map(transcript.canonical) })

            ZStack(alignment: .bottomLeading) {
                if rows.isEmpty {
                    VStack(spacing: 16) {
                        if case .error(let message) = model.status {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.orange)
                            Text(message)
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            if let cta = errorActionTitle {
                                Button(action: handleErrorAction) {
                                    Label(cta, systemImage: errorActionSymbol)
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
                        } else if model.isListening {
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
                                if !model.hasKey {
                                    showsSettings = true
                                    model.show(tr("Add your Soniox API key to start."))
                                } else {
                                    model.startListening()
                                    bumpAutoHide()
                                }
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
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            let samePrev = index > 0 && sameSpeaker(rows[index - 1].speaker, row.speaker, in: transcript)
                            let sameNext = index + 1 < rows.count && sameSpeaker(rows[index + 1].speaker, row.speaker, in: transcript)
                            CaptionRowView(
                                row: row, metrics: metrics, gutter: gutter,
                                bar: narrow, isFirstInTurn: !samePrev, isLastInTurn: !sameNext
                            )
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
                VStack(alignment: .leading, spacing: 8) {
                    statusOverlay(narrow: narrow, currentSpeaker: rows.last?.speaker)
                    if !rows.isEmpty, case .error(let message) = model.status {
                        Button(action: handleErrorAction) {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(message)
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                if let cta = errorActionTitle {
                                    Text(cta)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.tint)
                                        .fixedSize()
                                }
                            }
                            .font(.footnote)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .background(Color(white: 0.16), in: .capsule)
                        .overlay(Capsule().strokeBorder(.orange.opacity(0.45), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, showsControls ? 64 : 12)
                .animation(.smooth, value: showsControls)
            }
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .environment(\.locale, localizer.locale)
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
        .overlay(alignment: .bottom) {
            NoticeBanner()
                .padding(.bottom, 16)
        }
        .sheet(isPresented: $showsLanguages) {
            LanguageSheet()
                .environment(\.locale, localizer.locale)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsScreen()
                .environment(\.locale, localizer.locale)
        }
        .onChange(of: model.hasKey || model.isPreviewing) { _, active in
            if !active { dismiss() }
        }
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(.hidden)
        .onAppear { model.isShowingCaptions = true }
        .onDisappear { model.isShowingCaptions = false }
        .task(id: hideToken) {
            guard showsControls, model.isListening, !showsLanguages, !showsSettings else { return }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, showsControls, model.isListening, !showsLanguages, !showsSettings else { return }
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
        .onChange(of: showsSettings) { _, open in
            if !open { bumpAutoHide() }
        }
        .onChange(of: model.captionLanguage) {
            bumpAutoHide()
        }
    }

    private var errorActionTitle: String? {
        switch model.errorAction {
        case .openSystemSettings: tr("Open Settings")
        case .openAppSettings: tr("Settings")
        case .retry: tr("Try Again")
        case nil: nil
        }
    }

    private var errorActionSymbol: String {
        switch model.errorAction {
        case .openSystemSettings, .openAppSettings: "gearshape"
        case .retry, nil: "arrow.clockwise"
        }
    }

    private func handleErrorAction() {
        switch model.errorAction {
        case .openSystemSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .openAppSettings:
            showsSettings = true
        case .retry:
            model.startListening()
        case nil:
            break
        }
        bumpAutoHide()
    }

    private func sameSpeaker(_ a: SpeakerID?, _ b: SpeakerID?, in transcript: Transcript) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return transcript.canonical(a) == transcript.canonical(b)
    }

    @ViewBuilder
    private func statusOverlay(narrow: Bool, currentSpeaker: SpeakerID?) -> some View {
        let showsDot = !showsControls && model.status != .idle
        let speaker = narrow ? currentSpeaker : nil
        if showsDot || speaker != nil {
            HStack(spacing: 8) {
                if showsDot {
                    Circle()
                        .fill(model.status.dotColor)
                        .frame(width: 7, height: 7)
                        .opacity(model.status == .live ? Double(0.55 + 0.45 * model.level) : 0.85)
                }
                if let speaker {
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
                    .background(Color(white: 0.14), in: .capsule)
                }
            }
        }
    }

    private func bumpAutoHide() {
        hideToken += 1
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 36, height: 36).contentShape(.circle)
            }
            .accessibilityLabel(tr("Close"))

            Button {
                if !model.hasKey {
                    showsSettings = true
                    model.show(tr("Add your Soniox API key to start."))
                } else {
                    model.toggleListening()
                    bumpAutoHide()
                }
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
                    Picker(tr("Three-way translation"), selection: Binding(
                        get: { model.captionLanguageFilter ?? "" },
                        set: { model.captionLanguage = $0 }
                    )) {
                        Text(tr("All")).tag("")
                        let codes = model.languages.sessionConfig.threeWayLanguages
                        ForEach(codes, id: \.self) {
                            Text(Languages.name($0, in: Localizer.shared.locale)).tag($0)
                        }
                    }
                } label: {
                    Text(model.captionLanguageFilter?.uppercased() ?? tr("All"))
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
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

            if model.languages.mode != .transcribe {
                Button {
                    model.captionShowsOriginal.toggle()
                    bumpAutoHide()
                } label: {
                    Image(systemName: "character.bubble").frame(width: 36, height: 36).contentShape(.circle)
                        .foregroundStyle(model.captionShowsOriginal ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                }
                .accessibilityLabel(tr("Show Original"))
            }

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
    var isFirstInTurn = true
    var isLastInTurn = true

    var body: some View {
        HStack(alignment: bar ? .center : .firstTextBaseline, spacing: gutter > 0 ? metrics.gutterSpacing : 0) {
            if bar {
                let topInset: CGFloat = isFirstInTurn ? 4 : 0
                let bottomInset: CGFloat = isLastInTurn ? 4 : 0
                let topRadius: CGFloat = isFirstInTurn ? gutter / 2 : 0
                let bottomRadius: CGFloat = isLastInTurn ? gutter / 2 : 0
                UnevenRoundedRectangle(
                    topLeadingRadius: topRadius, bottomLeadingRadius: bottomRadius,
                    bottomTrailingRadius: bottomRadius, topTrailingRadius: topRadius
                )
                .fill(row.speaker.map { model.speakerColor($0) } ?? .clear)
                .frame(width: gutter, height: max(4, row.height - topInset - bottomInset))
                .padding(.top, topInset)
                .padding(.bottom, bottomInset)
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
