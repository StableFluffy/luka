import LukaKit
import SwiftUI

/// Mode, languages and context. Changes apply to a running session right away.
struct LanguageSheet: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Picker(tr("Mode"), selection: $model.languages.mode) {
                        Text(tr("Translate")).tag(TranslationMode.translate)
                        Text(tr("Two-way")).tag(TranslationMode.twoWay)
                        Text(tr("Three-way")).tag(TranslationMode.threeWay)
                        Text(tr("Transcribe")).tag(TranslationMode.transcribe)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text(footnote)
                }

                Section {
                    switch model.languages.mode {
                    case .translate:
                        LanguageRow(label: tr("From"), selection: $model.languages.source, allowsAuto: true)
                        LanguageRow(label: tr("To"), selection: $model.languages.target, allowsAuto: false)
                        Button(tr("Swap"), systemImage: "arrow.up.arrow.down") {
                            let s = model.languages.source
                            model.languages.source = model.languages.target
                            model.languages.target = s
                        }
                        .disabled(model.languages.source == "auto")
                    case .twoWay:
                        LanguageRow(label: tr("Between"), selection: $model.languages.languageA, allowsAuto: false)
                        LanguageRow(label: tr("and"), selection: $model.languages.languageB, allowsAuto: false)
                    case .threeWay:
                        LanguageRow(label: tr("Language A"), selection: $model.languages.languageA, allowsAuto: false)
                        LanguageRow(label: tr("Language B"), selection: $model.languages.languageB, allowsAuto: false)
                        LanguageRow(label: tr("Language C"), selection: $model.languages.languageC, allowsAuto: false)
                    case .transcribe:
                        LanguageRow(label: tr("Language"), selection: $model.languages.source, allowsAuto: true)
                    }
                }

                Section {
                    TextField(tr("Names, topics, jargon…"), text: $model.languages.context, axis: .vertical)
                        .lineLimit(2...6)
                } header: {
                    Text(tr("Context"))
                } footer: {
                    Text(tr("Helps recognition of names and terms. Applies from the next session."))
                }
            }
            .navigationTitle(tr("Languages"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done")) { dismiss() }
                }
            }
            .animation(.smooth, value: model.languages.mode)
        }
        .presentationDetents([.medium, .large])
    }

    private var footnote: String {
        switch model.languages.mode {
        case .translate: tr("Speech in any language is translated into one language.")
        case .twoWay: tr("For conversations: each side is translated into the other’s language.")
        case .threeWay: tr("Each language is translated into the other two. Uses three Soniox streams, so it costs three times as much.")
        case .transcribe: tr("Writes down what’s said, without translating.")
        }
    }
}

private struct LanguageRow: View {
    let label: String
    @Binding var selection: String
    let allowsAuto: Bool

    var body: some View {
        let locale = Localizer.shared.locale
        let languages = Languages.ordered(in: locale)
        Picker(label, selection: $selection) {
            if allowsAuto {
                Label(tr("Detect automatically"), systemImage: "sparkles").tag("auto")
            }
            Section {
                ForEach(languages.prefix(Languages.pinned.count), id: \.self) { Text(Languages.name($0, in: locale)).tag($0) }
            }
            Section {
                ForEach(languages.dropFirst(Languages.pinned.count), id: \.self) { Text(Languages.name($0, in: locale)).tag($0) }
            }
        }
        .pickerStyle(.navigationLink)
        // The separator follows the row's leading edge, not the selected value's icon.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}
