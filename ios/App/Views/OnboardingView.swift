import LukaKit
import SwiftUI

/// The first screen: Luka needs a Soniox key before anything else.
struct OnboardingView: View {
    @Environment(PhoneModel.self) private var model
    @State private var key = ""
    @State private var checking = false
    @State private var problem: String?
    @State private var showsPrivacy = false
    @FocusState private var focused: Bool

    private var trimmedKey: String {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    Image(systemName: "captions.bubble.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.tint)
                        .symbolRenderingMode(.hierarchical)
                    Text(verbatim: "Luka")
                        .font(.largeTitle.bold())
                    Text(tr("Live captions and translation for the people around you."))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("API key"))
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        SecureField(tr("Paste your Soniox API key"), text: $key)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focused)
                            .submitLabel(.go)
                            .onSubmit(connect)
                            .onChange(of: key) { problem = nil }
                        if key.isEmpty {
                            Button {
                                key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                            }
                            .accessibilityLabel(tr("Paste"))
                        } else {
                            Button {
                                key = ""
                                problem = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityLabel(tr("Clear key"))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12, style: .continuous))

                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    } else {
                        Text(tr("Your key stays in this device’s Keychain. Microphone audio is sent directly to Soniox — Luka has no server."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(spacing: 12) {
                    Button(action: connect) {
                        ZStack {
                            Text(tr("Connect Soniox")).opacity(checking ? 0 : 1)
                            if checking { ProgressView() }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(trimmedKey.isEmpty || checking)

                    Button {
                        focused = false
                        model.startPreview()
                    } label: {
                        Text(tr("Preview Sample Session"))
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(checking)
                }

                Text(tr("Bring your own Soniox API key. Luka pauses the stream when it goes quiet to reduce API usage."))
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)

                Button(tr("Privacy Policy")) {
                    focused = false
                    showsPrivacy = true
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showsPrivacy) {
            NavigationStack {
                PrivacyScreen()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done")) { showsPrivacy = false }
                        }
                    }
            }
            .environment(\.locale, Localizer.shared.locale)
        }
    }

    private func connect() {
        let candidate = trimmedKey
        guard !candidate.isEmpty, !checking else { return }
        checking = true
        problem = nil
        Task {
            let result = await model.submitKey(candidate)
            checking = false
            switch result {
            case .region:
                focused = false
            case .invalid:
                problem = tr("Soniox doesn’t recognize this key.")
            case .unreachable:
                focused = false
                model.show(tr("Offline — key wasn’t verified yet."))
            }
        }
    }
}
