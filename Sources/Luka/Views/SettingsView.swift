import LukaCore
import ServiceManagement
import SwiftUI
import LukaKit

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab(tr("General"), systemImage: "gearshape") { GeneralSettings() }
            Tab(tr("Captions"), systemImage: "captions.bubble") { CaptionSettings() }
            Tab(tr("Shortcuts"), systemImage: "command") { ShortcutSettings() }
        }
        .frame(width: 500)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var localizer = Localizer.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker(tr("Interface language"), selection: $localizer.language) {
                    ForEach(UILanguage.allCases, id: \.self) { Text(Localizer.displayName($0)).tag($0) }
                }
                Toggle(tr("Open at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) {
                        do {
                            if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                            model.show(error.localizedDescription)
                        }
                    }
                Toggle(tr("Show in Dock"), isOn: $model.showsInDock)
            } footer: {
                Text(tr("Luka keeps running in the menu bar, so ⌃⌥N can start a transcription at any time."))
            }
            Section {
                SecureField(tr("API key"), text: $model.apiKey)
                LabeledContent(tr("Region")) { KeyStatus() }
                LabeledContent(tr("Model")) { Text(SessionConfig.model).foregroundStyle(.secondary) }
            } header: {
                Text("Soniox")
            } footer: {
                Link(tr("Get a key at console.soniox.com"), destination: URL(string: "https://console.soniox.com")!)
            }
            Section {
                SourcePicker()
                MicrophonePicker()
                LabeledContent(tr("Languages")) { Text(model.languageSummary).foregroundStyle(.secondary) }
            } footer: {
                Text(tr("Change languages from the globe button while listening."))
            }
            Section {
                Toggle(tr("Pause when it’s quiet"), isOn: $model.pausesWhenQuiet)
            } footer: {
                Text(tr("After 3 minutes without sound, Luka closes the Soniox stream, which is billed while open, and starts again when sound returns."))
            }
            Section {
                TextField(tr("Context"), text: $model.context, prompt: Text(tr("Names, topics, jargon…")), axis: .vertical)
                    .lineLimit(3...6)
            } footer: {
                Text(tr("Helps recognition of names and terms. Applies from the next session."))
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
    }
}

/// The key's region, found from the key itself, or why it couldn't be.
struct KeyStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.keyState {
            case .checking:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(tr("Checking key…"))
                }
            case .invalid:
                Label(tr("Key not recognized"), systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
            case .unreachable:
                Text(model.region.title + " · " + tr("not checked, offline"))
            case .idle:
                Text(model.hasKey ? model.region.title : "—")
            }
        }
        .foregroundStyle(.secondary)
        .help(model.region.host)
    }
}

extension SonioxRegion {
    var title: String {
        switch self {
        case .us: tr("United States")
        case .eu: tr("European Union")
        case .jp: tr("Japan")
        case .in: tr("India")
        }
    }
}

private struct MicrophonePicker: View {
    @Environment(AppModel.self) private var model
    @State private var devices = InputDevices.shared

    var body: some View {
        @Bindable var model = model
        Picker(tr("Microphone"), selection: $model.microphone) {
            Text(tr("System Default")).tag(String?.none)
            Divider()
            ForEach(devices.all) { Text($0.name).tag(Optional($0.uid)) }
            if let uid = model.microphone, !devices.all.contains(where: { $0.uid == uid }) {
                Text(tr("Disconnected device")).tag(Optional(uid))
            }
        }
        .disabled(model.audioSource == .system)
    }
}

private struct CaptionSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle(tr("Liquid Glass"), isOn: $model.liquidGlass)
                    .disabled(!LukaGlassSupport.available)
            } footer: {
                Text(LukaGlassSupport.available
                     ? tr("Turn off for solid, higher-contrast captions and controls.")
                     : tr("Liquid Glass needs macOS 26. Luka uses system materials on this Mac."))
            }
            Section {
                Picker(tr("Show captions"), selection: $model.captionVisibility) {
                    Text(tr("While listening")).tag(CaptionVisibility.whileListening)
                    Text(tr("Always")).tag(CaptionVisibility.always)
                }
            } footer: {
                Text(model.captionVisibility == .whileListening
                     ? tr("Captions fade in when Luka starts listening and out when you finish. ⌃⌥C hides or shows them anytime.")
                     : tr("Captions stay until you hide them with ⌃⌥C."))
            }
            Section {
                Picker(tr("Style"), selection: $model.captionStyle) {
                    ForEach(CaptionStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent(tr("Text size")) {
                    HStack {
                        Slider(value: $model.captionFontSize, in: AppModel.captionFontRange, step: 2)
                        Text(verbatim: "\(Int(model.captionFontSize))").monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                }
                Stepper(value: $model.captionLines, in: AppModel.captionLineRange) {
                    LabeledContent(tr("Lines"), value: "\(model.captionLines)")
                }
                Toggle(tr("Show Original"), isOn: $model.captionShowsOriginal)
                Toggle(tr("Keep on Top"), isOn: $model.captionPinned)
                Picker(tr("Three-way translation"), selection: $model.captionLanguage) {
                    Text(tr("All")).tag("")
                    let codes = model.sessionConfig.threeWayLanguages
                    ForEach(codes, id: \.self) { Text(Languages.name($0, in: Localizer.shared.locale)).tag($0) }
                    if !model.captionLanguage.isEmpty, !codes.contains(model.captionLanguage) {
                        Text(Languages.name(model.captionLanguage, in: Localizer.shared.locale)).tag(model.captionLanguage)
                    }
                }
            } footer: {
                Text(tr("Drag the caption’s top or bottom edge to add lines, its sides to resize. Drop it near the center and it snaps."))
                + Text(verbatim: " ")
                + Text(tr("In three-way mode, captions can show one translation, with the original small above it. Shared Captions always shows all."))
            }
            Section(tr("Transcript")) {
                LabeledContent(tr("Text size")) {
                    HStack {
                        Slider(value: $model.transcriptFontSize, in: AppModel.transcriptFontRange, step: 1)
                        Text(verbatim: "\(Int(model.transcriptFontSize))").monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                }
                Toggle(tr("Show Original"), isOn: $model.transcriptShowsOriginal)
            }
            Section {
                LabeledContent(tr("Text size")) {
                    HStack {
                        Slider(value: $model.presenterFontSize, in: AppModel.presenterFontRange, step: 4)
                        Text(verbatim: "\(Int(model.presenterFontSize))").monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                }
            } header: {
                Text(tr("Shared Captions"))
            } footer: {
                Text(tr("A regular window for sharing in video calls, with every translation and the original. Open it with ⌘3 and pick it when sharing a window."))
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
    }
}

private struct ShortcutSettings: View {
    private var local: [(String, [String])] {
        [
            (tr("Start / Pause"), ["⌘", "R"]),
            (tr("Finish Session"), ["⌘", "."]),
            (tr("New Session"), ["⌘", "N"]),
            (tr("Name whoever is speaking"), ["⌘", "E"]),
            (tr("Captions"), ["⌘", "1"]),
            (tr("Show Transcript"), ["⌘", "2"]),
            (tr("Shared Captions Window"), ["⌘", "3"]),
            (tr("Bigger / Smaller Text"), ["⌘", "+", "−"]),
            (tr("More / Fewer Caption Lines"), ["⌘", "↑", "↓"]),
            (tr("Show Original"), ["⌥", "⌘", "O"]),
            (tr("Keep Captions on Top"), ["⌥", "⌘", "T"]),
            (tr("Copy Transcript"), ["⇧", "⌘", "C"]),
            (tr("Export Transcript…"), ["⌘", "S"]),
        ]
    }

    var body: some View {
        Form {
            Section(tr("Works from any app")) {
                ForEach(GlobalShortcut.allCases, id: \.self) { shortcut in
                    LabeledContent(shortcut.title) { KeyCaps(keys: shortcut.keys) }
                }
            }
            Section(tr("In Luka")) {
                ForEach(local, id: \.0) { row in
                    LabeledContent(row.0) { KeyCaps(keys: row.1) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
    }
}
