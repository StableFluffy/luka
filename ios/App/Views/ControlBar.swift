import LukaKit
import SwiftUI

/// The live session's controls, floating over the transcript like the Mac's: a status pill, then
/// languages, Listen, Stop (when active) and captions in glass.
struct ControlBar: View {
    @Environment(PhoneModel.self) private var model
    @Binding var showsLanguages: Bool
    @Binding var showsCaptions: Bool
    @Binding var showsSettings: Bool
    @State private var pip = CaptionPiP.shared
    @Namespace private var glass

    var body: some View {
        let streamOpen = model.isListening || model.status == .paused
        VStack(spacing: 10) {
            StatusPill(showsLanguages: $showsLanguages, showsSettings: $showsSettings)
            LukaGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    RoundButton(symbol: model.languages.mode == .transcribe ? "text.quote" : "globe", label: tr("Languages")) {
                        showsLanguages = true
                    }
                    .lukaGlassID("languages", in: glass)

                    ListenButton(showsSettings: $showsSettings)
                        .lukaGlassID("listen", in: glass)

                    if streamOpen {
                        RoundButton(symbol: "stop.fill", label: tr("Finish Session"), symbolSize: 15) {
                            withAnimation(.smooth) { model.endSession() }
                        }
                        .lukaGlassID("stop", in: glass)
                        .transition(.scale.combined(with: .opacity))
                    }

                    RoundButton(symbol: pip.isActive ? "pip.fill" : "captions.bubble", label: tr("Captions")) {
                        showsCaptions = true
                    }
                    .contextMenu {
                        Button(tr("Show Captions"), systemImage: "captions.bubble") { showsCaptions = true }
                        if CaptionPiP.isSupported {
                            Button(tr("Captions over other apps"), systemImage: pip.isActive ? "pip.exit" : "pip.enter") {
                                pip.toggle()
                            }
                        }
                    }
                    .lukaGlassID("captions", in: glass)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .animation(.smooth(duration: 0.3), value: model.isListening)
        .animation(.smooth(duration: 0.3), value: streamOpen)
    }
}

/// What's listening and how it's going, or a tappable language / error-recovery pill.
private struct StatusPill: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Binding var showsLanguages: Bool
    @Binding var showsSettings: Bool

    var body: some View {
        Group {
            switch model.status {
            case .error(let message):
                Button(action: handleErrorTap) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(message)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        if let cta = errorActionLabel {
                            Text(cta)
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                                .fixedSize()
                        }
                    }
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .lukaGlass(.regular.interactive(), in: .capsule)

            case .idle:
                if !model.hasKey {
                    Button { showsSettings = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tint)
                            Text(tr("Preview mode · Add API key"))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .lukaGlass(.regular.interactive(), in: .capsule)
                } else {
                    Button { showsLanguages = true } label: {
                        HStack(spacing: 5) {
                            Text(model.languageSummary)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .lukaGlass(.regular.interactive(), in: .capsule)
                }

            default:
                HStack(spacing: 7) {
                    Circle()
                        .fill(model.status.dotColor)
                        .frame(width: 7, height: 7)
                    Text(model.status.label)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    if let started = model.startedAt {
                        Text(timerInterval: started...Date.distantFuture, countsDown: false)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                    }
                }
                .font(.footnote)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .lukaGlass(.regular, in: .capsule)
            }
        }
        .animation(.smooth, value: model.status)
    }

    private var errorActionLabel: String? {
        switch model.errorAction {
        case .openSystemSettings: tr("Open Settings")
        case .openAppSettings: tr("Settings")
        case .retry: tr("Try Again")
        case nil: nil
        }
    }

    private func handleErrorTap() {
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
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    var symbolSize: CGFloat = 18
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: .medium))
                .frame(width: 50, height: 50)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .lukaGlass(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }
}

/// Start, pause or resume: the Mac's Listen button.
private struct ListenButton: View {
    @Environment(PhoneModel.self) private var model
    @Binding var showsSettings: Bool

    private var title: String {
        if model.isListening { return tr("Pause") }
        if model.status == .paused { return tr("Resume") }
        if !model.hasKey { return tr("Start Listening") }
        return model.transcript.lines.isEmpty ? tr("Start Listening") : tr("Continue")
    }

    var body: some View {
        Button {
            if !model.hasKey {
                showsSettings = true
                model.show(tr("Add your Soniox API key to start."))
            } else {
                model.toggleListening()
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: model.isListening ? "pause.fill" : "mic.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.interpolate)
                if model.isListening {
                    LevelBars(level: model.level, active: model.status == .live)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 50)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .lukaGlass(.regular.tint(model.isListening ? .red : .accentColor).interactive(), in: .capsule)
        .sensoryFeedback(.impact, trigger: model.isListening)
    }
}

/// A waveform that fills with the input level, as on the Mac.
private struct LevelBars: View {
    var level: Float
    var active: Bool

    var body: some View {
        Image(systemName: "waveform", variableValue: active ? Double(0.25 + 0.75 * min(1, level * 1.3)) : 0.25)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: 14, weight: .semibold))
            .animation(.smooth(duration: 0.12), value: level)
    }
}
