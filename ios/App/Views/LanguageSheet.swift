import LukaKit
import SwiftUI

/// Mode, languages and context. Changes apply to a running session right away.
struct LanguageSheet: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Namespace private var modeSelection

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        modeTile(.translate, "globe", tr("Translate"))
                        modeTile(.twoWay, "arrow.left.arrow.right", tr("Two-way"))
                        modeTile(.threeWay, "point.3.connected.trianglepath.dotted", tr("Three-way"))
                        modeTile(.transcribe, "text.quote", tr("Transcribe"))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } footer: {
                    Text(footnote)
                }

                Section {
                    switch model.languages.mode {
                    case .translate:
                        LanguageRow(label: tr("From"), selection: Binding(
                            get: { model.languages.source },
                            set: { next in
                                updateLanguages {
                                    if next == $0.target, $0.source != "auto" {
                                        $0.target = $0.source
                                    }
                                    $0.source = next
                                }
                            }
                        ), allowsAuto: true)
                        LanguageRow(label: tr("To"), selection: Binding(
                            get: { model.languages.target },
                            set: { next in
                                updateLanguages {
                                    if next == $0.source {
                                        $0.source = $0.target
                                    }
                                    $0.target = next
                                }
                            }
                        ), allowsAuto: false)
                        if model.languages.source != "auto" {
                            Button(tr("Swap"), systemImage: "arrow.up.arrow.down") {
                                updateLanguages {
                                    let s = $0.source
                                    $0.source = $0.target
                                    $0.target = s
                                }
                            }
                        }
                    case .twoWay:
                        LanguageRow(label: tr("Between"), selection: Binding(
                            get: { model.languages.languageA },
                            set: { next in
                                updateLanguages {
                                    if next == $0.languageB { $0.languageB = $0.languageA }
                                    $0.languageA = next
                                }
                            }
                        ), allowsAuto: false)
                        LanguageRow(label: tr("and"), selection: Binding(
                            get: { model.languages.languageB },
                            set: { next in
                                updateLanguages {
                                    if next == $0.languageA { $0.languageA = $0.languageB }
                                    $0.languageB = next
                                }
                            }
                        ), allowsAuto: false)
                        Button(tr("Swap"), systemImage: "arrow.up.arrow.down") {
                            updateLanguages {
                                let a = $0.languageA
                                $0.languageA = $0.languageB
                                $0.languageB = a
                            }
                        }
                    case .threeWay:
                        LanguageRow(label: tr("Language A"), selection: Binding(
                            get: { model.languages.languageA },
                            set: { next in
                                updateLanguages {
                                    if next == $0.languageB { $0.languageB = $0.languageA }
                                    else if next == $0.languageC { $0.languageC = $0.languageA }
                                    $0.languageA = next
                                }
                            }
                        ), allowsAuto: false)
                        LanguageRow(label: tr("Language B"), selection: Binding(
                            get: { model.languages.languageB },
                            set: { next in
                                updateLanguages {
                                    if next == $0.languageA { $0.languageA = $0.languageB }
                                    else if next == $0.languageC { $0.languageC = $0.languageB }
                                    $0.languageB = next
                                }
                            }
                        ), allowsAuto: false)
                        LanguageRow(label: tr("Language C"), selection: Binding(
                            get: { model.languages.languageC },
                            set: { next in
                                updateLanguages {
                                    if next == $0.languageA { $0.languageA = $0.languageC }
                                    else if next == $0.languageB { $0.languageB = $0.languageC }
                                    $0.languageC = next
                                }
                            }
                        ), allowsAuto: false)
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

    private func updateLanguages(_ transform: (inout LanguageSettings) -> Void) {
        var next = model.languages
        transform(&next)
        model.languages = next
    }

    private func modeTile(_ mode: TranslationMode, _ symbol: String, _ title: String) -> some View {
        let selected = model.languages.mode == mode
        return Button {
            withAnimation(.smooth(duration: 0.25)) { model.languages.mode = mode }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.6))
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.gradient)
                        .matchedGeometryEffect(id: "mode", in: modeSelection)
                }
            }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
        NavigationLink {
            LanguagePickerList(title: label, selection: $selection, allowsAuto: allowsAuto)
        } label: {
            HStack {
                Text(label)
                Spacer(minLength: 12)
                if selection == "auto" {
                    Label(tr("Auto"), systemImage: "sparkles")
                        .foregroundStyle(.secondary)
                } else {
                    Text(Languages.name(selection, in: locale))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct LanguagePickerList: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @Binding var selection: String
    let allowsAuto: Bool
    @State private var query = ""

    var body: some View {
        let locale = Localizer.shared.locale
        let all = Languages.ordered(in: locale)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pinned = Array(all.prefix(Languages.pinned.count))
        let rest = Array(all.dropFirst(Languages.pinned.count))
        let matches = q.isEmpty ? [] : all.filter { Languages.matches($0, query: q, in: locale) }
        let autoMatches = !q.isEmpty && allowsAuto && (
            tr("Detect automatically").localizedCaseInsensitiveContains(q)
                || tr("Auto").localizedCaseInsensitiveContains(q)
                || "Detect automatically".localizedCaseInsensitiveContains(q)
                || "Auto".localizedCaseInsensitiveContains(q)
        )

        List {
            if q.isEmpty {
                if allowsAuto {
                    Section {
                        row(code: "auto", name: tr("Detect automatically"), systemImage: "sparkles")
                    }
                }
                Section {
                    ForEach(pinned, id: \.self) { code in
                        row(code: code, name: Languages.name(code, in: locale))
                    }
                }
                Section {
                    ForEach(rest, id: \.self) { code in
                        row(code: code, name: Languages.name(code, in: locale))
                    }
                }
            } else {
                if autoMatches {
                    row(code: "auto", name: tr("Detect automatically"), systemImage: "sparkles")
                }
                ForEach(matches, id: \.self) { code in
                    row(code: code, name: Languages.name(code, in: locale))
                }
            }
        }
        .overlay {
            if !q.isEmpty, !autoMatches, matches.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search languages"))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(code: String, name: String, systemImage: String? = nil) -> some View {
        Button {
            selection = code
            dismiss()
        } label: {
            HStack {
                if let systemImage {
                    Label(name, systemImage: systemImage)
                } else {
                    Text(name)
                }
                Spacer()
                if selection == code {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .foregroundStyle(.primary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
