import LukaKit
import SwiftUI

struct SettingsScreen: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    SecureField(tr("API key"), text: $model.apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    KeyStatusRow()
                    Link(tr("Get a key at console.soniox.com"), destination: URL(string: "https://console.soniox.com")!)
                } header: {
                    Text(verbatim: "Soniox")
                }

                Section {
                    Toggle(tr("Pause when it’s quiet"), isOn: $model.pausesWhenQuiet)
                } footer: {
                    Text(tr("After 3 minutes without sound, Luka closes the Soniox stream, which is billed while open, and starts again when sound returns."))
                }

                Section(tr("Transcript")) {
                    Toggle(tr("Show Original"), isOn: $model.showsOriginal)
                    Stepper(value: $model.transcriptFontSize, in: PhoneModel.transcriptFontRange, step: 1) {
                        LabeledContent(tr("Text size"), value: "\(Int(model.transcriptFontSize))")
                    }
                }

                Section(tr("Captions")) {
                    Toggle(tr("Show Original"), isOn: $model.captionShowsOriginal)
                    Stepper(value: $model.captionFontSize, in: PhoneModel.captionFontRange, step: 2) {
                        LabeledContent(tr("Text size"), value: "\(Int(model.captionFontSize))")
                    }
                }

                Section {
                    Button(tr("Interface language")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    LabeledContent(tr("Version"), value: Self.version)
                    let logs = Self.logs
                    if !logs.isEmpty {
                        ShareLink(items: logs) {
                            Text(tr("Share Diagnostic Logs"))
                        }
                    }
                    Link(destination: URL(string: "https://github.com/StableFluffy/luka")!) {
                        Text(verbatim: "GitHub")
                    }
                }
            }
            .navigationTitle(tr("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done")) { dismiss() }
                }
            }
        }
    }

    /// The capture log. No audio and no transcript text.
    private static var logs: [URL] {
        FileManager.default.fileExists(atPath: AudioLog.url.path) ? [AudioLog.url] : []
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

private struct KeyStatusRow: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        switch model.keyState {
        case .checking:
            Label { Text(tr("Checking key…")) } icon: { ProgressView() }
                .foregroundStyle(.secondary)
        case .invalid:
            Label(tr("Key not recognized"), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .unreachable:
            Label(tr("not checked, offline"), systemImage: "wifi.slash")
                .foregroundStyle(.secondary)
        case .idle:
            if model.hasKey {
                LabeledContent(tr("Region"), value: model.region.displayName)
            }
        }
    }
}

extension SonioxRegion {
    var displayName: String {
        switch self {
        case .us: tr("United States")
        case .eu: tr("European Union")
        case .jp: tr("Japan")
        case .in: tr("India")
        }
    }
}
