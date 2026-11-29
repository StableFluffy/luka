import LukaKit
import SwiftUI

/// The transcript as turns, following the newest words while live unless scrolled up.
struct TranscriptScroll: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript
    let isLive: Bool
    let onSpeaker: (SpeakerID) -> Void
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var following = true
    @State private var editingLineID: Int?

    var body: some View {
        ZStack {
            if transcript.isEmpty {
                EmptyTranscript(isLive: isLive)
                    .transition(.opacity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        let provisional = isLive ? transcript.provisional : nil
                        let joins = joinsLastTurn(provisional)
                        let lastTurn = transcript.turns.last?.id
                        let canEdit = !isLive || !model.isListening
                        ForEach(transcript.turns) { turn in
                            TurnView(
                                transcript: transcript,
                                turn: turn,
                                live: joins && turn.id == lastTurn ? provisional : nil,
                                canEdit: canEdit,
                                onSpeaker: onSpeaker,
                                onEditLine: { editingLineID = $0 }
                            )
                        }
                        if let p = provisional, !joins {
                            TurnView(
                                transcript: transcript,
                                turn: Turn(speaker: p.speaker.map(transcript.canonical), lines: []),
                                live: p,
                                canEdit: false,
                                onSpeaker: onSpeaker,
                                onEditLine: { _ in }
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollPosition($position)
                .defaultScrollAnchor(isLive ? .bottom : .top)
                .onScrollGeometryChange(for: Bool.self) { geo in
                    // The visible rect, not the container: the navigation bar's inset would otherwise
                    // keep the bottom out of reach and stop following for good. When the scroll view
                    // hasn't sized yet or the entire transcript fits in the viewport (e.g. on iPad),
                    // treat it as already at the bottom.
                    guard geo.containerSize.height > 0, geo.contentSize.height > geo.containerSize.height else {
                        return true
                    }
                    return geo.visibleRect.maxY >= geo.contentSize.height - 80
                } action: { _, atBottom in
                    following = atBottom
                }
                .onChange(of: transcript.updatedAt) { followIfNeeded() }
                .onChange(of: transcript.lines.last?.translatedText.count) { followIfNeeded() }
                .onChange(of: transcript.lines.last?.original.count) { followIfNeeded() }
                .onChange(of: transcript.lines.count) { followIfNeeded() }
                .onChange(of: transcript.provisional?.text) { followIfNeeded() }
                .overlay(alignment: .bottomTrailing) {
                    if isLive, !following {
                        Button {
                            following = true
                            withAnimation(.smooth) { position.scrollTo(edge: .bottom) }
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 40, height: 40)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .lukaGlass(.regular.interactive(), in: .circle)
                        .padding(16)
                        .accessibilityLabel(tr("Jump to Live"))
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.smooth, value: transcript.isEmpty)
        .animation(.smooth, value: following)
        .sheet(item: Binding(
            get: { editingLineID.map { LineRef(id: $0) } },
            set: { editingLineID = $0?.id }
        )) { ref in
            if let line = transcript.lines.first(where: { $0.id == ref.id }) {
                EditLineSheet(transcript: transcript, line: line)
            }
        }
    }

    private func joinsLastTurn(_ p: Provisional?) -> Bool {
        guard let p, let last = transcript.turns.last else { return false }
        return p.speaker.map(transcript.canonical) == last.speaker || p.speaker == nil
    }

    private func followIfNeeded() {
        guard isLive, following else { return }
        withAnimation(.smooth(duration: 0.3)) { position.scrollTo(edge: .bottom) }
    }
}

private struct LineRef: Identifiable {
    let id: Int
}

struct TurnView: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript
    let turn: Turn
    /// Words still being recognized, when they belong to this turn.
    let live: Provisional?
    let canEdit: Bool
    let onSpeaker: (SpeakerID) -> Void
    let onEditLine: (Int) -> Void

    var body: some View {
        let size = model.transcriptFontSize
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let speaker = turn.speaker {
                    Button { onSpeaker(transcript.canonical(speaker)) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(model.speakerColor(speaker, in: transcript)).frame(width: 7, height: 7)
                            Text(model.speakerName(speaker, in: transcript))
                                .font(.system(size: max(12, size - 3), weight: .semibold))
                                .foregroundStyle(model.speakerColor(speaker, in: transcript))
                                .lineLimit(1)
                        }
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr("Rename speaker"))
                }
                if let start = turn.lines.first?.startedAt {
                    Text(start, format: .dateTime.hour().minute().second())
                        .font(.system(size: max(11, size - 5)).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                let liveJoinsLine = turn.lines.last.map { $0.isOpen && $0.id == transcript.lines.last?.id } ?? false
                ForEach(turn.lines) { line in
                    LineView(line: line, showOriginal: model.showsOriginal, size: size,
                             provisional: liveJoinsLine && line.id == turn.lines.last?.id ? live : nil)
                        .contextMenu {
                            Button(tr("Copy"), systemImage: "doc.on.doc") {
                                let parts = model.showsOriginal
                                    ? [line.translatedText, line.original]
                                    : [line.primary]
                                UIPasteboard.general.string = parts.filter { !$0.isEmpty }.joined(separator: "\n")
                                model.show(tr("Copied"))
                            }
                            if canEdit {
                                Button(tr("Edit Line"), systemImage: "pencil") {
                                    onEditLine(line.id)
                                }
                            }
                            Button(tr("Delete Line"), systemImage: "trash", role: .destructive) {
                                withAnimation(.smooth) {
                                    transcript.delete(line: line.id)
                                    model.save(transcript)
                                }
                            }
                        }
                }
                if let p = live, !liveJoinsLine {
                    Text(p.text)
                        .font(.system(size: size))
                        .foregroundStyle(.tertiary)
                        .transition(.opacity)
                }
            }
            .padding(.leading, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LineView: View {
    let line: Line
    let showOriginal: Bool
    let size: Double
    let provisional: Provisional?

    var body: some View {
        let live = provisional?.text ?? ""
        VStack(alignment: .leading, spacing: 4) {
            if line.expectsTranslation {
                let pending = [line.pendingOriginal, live].filter { !$0.isEmpty }.joined(separator: " ")
                let translations = line.translations
                if translations.count > 1 {
                    ForEach(translations.indices, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: (translations[i].language ?? "").uppercased())
                                .font(.system(size: max(10, size - 7), weight: .semibold).monospaced())
                                .foregroundStyle(.tertiary)
                            Text(translations[i].text).font(.system(size: size))
                        }
                    }
                } else if !line.translatedText.isEmpty || pending.isEmpty {
                    Text(line.translatedText)
                        .font(.system(size: size))
                }
                if showOriginal {
                    Text("\(Text(line.original))\(Text(live.isEmpty ? "" : (line.original.isEmpty ? live : " " + live)).foregroundStyle(.tertiary))")
                        .font(.system(size: max(12, size - 3)))
                        .foregroundStyle(.secondary)
                } else if !pending.isEmpty {
                    Text(pending)
                        .font(.system(size: size))
                        .foregroundStyle(.tertiary)
                }
            } else {
                Text("\(Text(line.original))\(Text(live.isEmpty ? "" : (line.original.isEmpty ? live : " " + live)).foregroundStyle(.tertiary))")
                    .font(.system(size: size))
            }
        }
        .lineSpacing(size * 0.16)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }
}

private struct EditLineSheet: View {
    private struct TranslationDraft: Identifiable {
        let id: String
        let language: String?
        var text: String
    }

    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let transcript: Transcript
    let line: Line
    @State private var originalDraft: String
    @State private var singleTranslationDraft: String
    @State private var multiTranslationDrafts: [TranslationDraft]

    init(transcript: Transcript, line: Line) {
        self.transcript = transcript
        self.line = line
        _originalDraft = State(initialValue: line.original)
        _singleTranslationDraft = State(initialValue: line.translation)
        let multi: [TranslationDraft] = if line.extraTranslations?.isEmpty ?? true {
            []
        } else {
            line.translations.enumerated().map { idx, item in
                TranslationDraft(id: item.language ?? "#\(idx)", language: item.language, text: item.text)
            }
        }
        _multiTranslationDrafts = State(initialValue: multi)
    }

    var body: some View {
        NavigationStack {
            Form {
                if line.expectsTranslation {
                    Section(tr("Translation")) {
                        if multiTranslationDrafts.isEmpty {
                            TextField(tr("Translation"), text: $singleTranslationDraft, axis: .vertical)
                                .lineLimit(2...8)
                        } else {
                            ForEach($multiTranslationDrafts) { $draft in
                                VStack(alignment: .leading, spacing: 4) {
                                    if let code = draft.language {
                                        Text(Languages.name(code, in: Localizer.shared.locale))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    TextField(tr("Translation"), text: $draft.text, axis: .vertical)
                                        .lineLimit(2...8)
                                }
                            }
                        }
                    }
                }
                Section(tr("Original")) {
                    TextField(tr("Original"), text: $originalDraft, axis: .vertical)
                        .lineLimit(2...8)
                }
            }
            .navigationTitle(tr("Edit Line"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save")) {
                        commit()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func commit() {
        transcript.edit(line: line.id, original: originalDraft)
        if line.expectsTranslation {
            if multiTranslationDrafts.isEmpty {
                transcript.edit(line: line.id, translation: singleTranslationDraft)
            } else {
                for draft in multiTranslationDrafts {
                    transcript.edit(line: line.id, translation: draft.text, language: draft.language)
                }
            }
        }
        model.save(transcript)
    }
}

private struct EmptyTranscript: View {
    @Environment(PhoneModel.self) private var model
    let isLive: Bool

    var body: some View {
        if isLive {
            VStack(spacing: 22) {
                switch model.status {
                case .idle, .error:
                    Image(systemName: "waveform")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(.tint)
                    // The languages are in the control bar's status line, just below.
                    Text(tr("Ready when you are"))
                        .font(.title3.weight(.semibold))
                default:
                    ProgressView()
                    Text(model.status.label)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView(tr("Nothing yet"), systemImage: "text.bubble")
        }
    }
}
