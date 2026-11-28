import LukaKit
import SwiftUI

/// The live session's controls, floating over the transcript like the Mac's: a status pill, then
/// languages, Listen and captions in glass.
struct ControlBar: View {
    @Environment(PhoneModel.self) private var model
    @Binding var showsLanguages: Bool
    @Binding var showsCaptions: Bool
    @Namespace private var glass

    var body: some View {
        VStack(spacing: 10) {
            StatusPill()
            LukaGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    RoundButton(symbol: model.languages.mode == .transcribe ? "text.quote" : "globe", label: tr("Languages")) {
                        showsLanguages = true
                    }
                    .lukaGlassID("languages", in: glass)
                    ListenButton()
                        .lukaGlassID("listen", in: glass)
                    RoundButton(symbol: "captions.bubble", label: tr("Captions")) { showsCaptions = true }
                        .lukaGlassID("captions", in: glass)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .animation(.smooth(duration: 0.3), value: model.isListening)
    }
}

/// What's listening and how it's going, or the languages while idle.
private struct StatusPill: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        HStack(spacing: 7) {
            switch model.status {
            case .error(let message):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            case .idle:
                Text(model.languageSummary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            default:
                Circle()
                    .fill(model.status == .live ? Color.red : [.connecting, .reconnecting].contains(model.status) ? .orange : .secondary)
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
        }
        .font(.footnote)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .lukaGlass(.regular, in: .capsule)
        .animation(.smooth, value: model.status)
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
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

    private var title: String {
        if model.isListening { return tr("Pause") }
        if model.status == .paused { return tr("Resume") }
        return model.transcript.lines.isEmpty ? tr("Start Listening") : tr("Continue")
    }

    var body: some View {
        Button { model.toggleListening() } label: {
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
