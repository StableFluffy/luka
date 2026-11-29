import LukaKit
import SwiftUI

struct SettingsScreen: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var localizer = Localizer.shared
    @State private var draftKey = ""
    @State private var savingKey = false
    @State private var keyProblem: String?
    @State private var confirmingRemoveKey = false

    private var trimmedDraft: String {
        draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var keyHasChanged: Bool {
        !trimmedDraft.isEmpty && trimmedDraft != model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        SecureField(model.hasKey ? tr("API key") : tr("Paste your Soniox API key"), text: $draftKey)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit(saveKey)
                            .onChange(of: draftKey) { keyProblem = nil }
                        if draftKey.isEmpty {
                            Button {
                                draftKey = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(tr("Paste"))
                        } else {
                            Button {
                                draftKey = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(tr("Clear key"))
                        }
                    }

                    if keyHasChanged {
                        Button(action: saveKey) {
                            HStack {
                                Text(tr("Save Key"))
                                Spacer()
                                if savingKey { ProgressView() }
                            }
                        }
                        .disabled(savingKey)
                    }

                    if let keyProblem {
                        Label(keyProblem, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    } else {
                        KeyStatusRow()
                    }

                    LabeledContent(tr("Model"), value: SessionConfig.model)

                    if model.hasKey {
                        Button(tr("Remove API Key"), role: .destructive) {
                            confirmingRemoveKey = true
                        }
                        .disabled(savingKey)
                        .confirmationDialog(tr("Remove API key?"), isPresented: $confirmingRemoveKey, titleVisibility: .visible) {
                            Button(tr("Remove"), role: .destructive) {
                                model.removeAPIKey()
                                dismiss()
                            }
                        } message: {
                            Text(tr("You’ll need to enter an API key again to listen."))
                        }
                    } else if model.isPreviewing {
                        Button(tr("Back to Setup")) {
                            model.exitPreview()
                            dismiss()
                        }
                        .disabled(savingKey)
                    }
                } header: {
                    Text(verbatim: "Soniox")
                } footer: {
                    Text(tr("Uses your own Soniox API key. Your key stays in this device’s Keychain."))
                }

                Section {
                    Toggle(tr("Pause when it’s quiet"), isOn: $model.pausesWhenQuiet)
                } footer: {
                    Text(tr("After 3 minutes without sound, Luka closes the Soniox stream to reduce API usage and starts again when sound returns."))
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
                    if model.languages.mode == .threeWay {
                        Picker(tr("Three-way translation"), selection: $model.captionLanguage) {
                            Text(tr("All")).tag("")
                            let codes = model.languages.sessionConfig.threeWayLanguages
                            ForEach(codes, id: \.self) {
                                Text(Languages.name($0, in: Localizer.shared.locale)).tag($0)
                            }
                            if !model.captionLanguage.isEmpty, !codes.contains(model.captionLanguage) {
                                Text(Languages.name(model.captionLanguage, in: Localizer.shared.locale)).tag(model.captionLanguage)
                            }
                        }
                    }
                }

                Section {
                    Picker(tr("Interface language"), selection: $localizer.language) {
                        ForEach(UILanguage.allCases, id: \.self) {
                            Text(Localizer.displayName($0)).tag($0)
                        }
                    }
                    LabeledContent(tr("Version"), value: Self.version)
                    let logs = Self.logs
                    if !logs.isEmpty {
                        ShareLink(items: logs) {
                            Text(tr("Share Diagnostic Logs"))
                        }
                    }
                    NavigationLink(tr("Privacy")) {
                        PrivacyScreen()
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
            .onAppear { draftKey = model.apiKey }
        }
        .overlay(alignment: .top) { NoticeBanner() }
    }

    private func saveKey() {
        let candidate = trimmedDraft
        guard !candidate.isEmpty, !savingKey else { return }
        let wasFirstKey = !model.hasKey
        savingKey = true
        keyProblem = nil
        Task {
            let result = await model.submitKey(candidate)
            savingKey = false
            switch result {
            case .region:
                guard model.apiKey == candidate else { return }
                draftKey = candidate
                model.show(wasFirstKey ? tr("API key saved") : tr("API key updated"))
                if wasFirstKey { dismiss() }
            case .invalid:
                keyProblem = tr("Soniox doesn’t recognize this key.")
            case .unreachable:
                guard model.apiKey == candidate else { return }
                draftKey = candidate
                model.show(tr("Offline — key wasn’t verified yet."))
                if wasFirstKey { dismiss() }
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
    @State private var localizer = Localizer.shared

    var body: some View {
        let _ = localizer.language
        switch model.keyState {
        case .checking:
            Label { Text(tr("Checking key…")) } icon: { ProgressView() }
                .foregroundStyle(.secondary)
        case .invalid:
            Label(tr("Key not recognized"), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .unreachable:
            LabeledContent(tr("Region"), value: "\(model.region.displayName) · \(tr("not checked, offline"))")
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

struct PrivacyScreen: View {
    var body: some View {
        Form {
            Section(tr("Microphone & Soniox")) {
                Text(tr("When you start listening, microphone audio is streamed directly from your device to Soniox using your own API key for real-time speech recognition and translation. Luka has no backend server and never receives your audio or transcripts."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section(tr("On-Device Storage")) {
                Text(tr("Your Soniox API key is stored in this device’s Keychain. Saved transcripts and preferences stay on this device and can be deleted at any time."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section(tr("No Tracking")) {
                Text(tr("Luka includes no ads, analytics, or third-party tracking SDKs. Diagnostic logs contain only audio session events — never audio or transcript text — and are shared only when you choose to export them."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Section {
                Link(tr("Open Privacy Policy on GitHub"), destination: URL(string: "https://github.com/StableFluffy/luka#privacy")!)
            }
        }
        .navigationTitle(tr("Privacy Policy"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
