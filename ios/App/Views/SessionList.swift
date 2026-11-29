import LukaKit
import SwiftUI

/// Every session, the live one first, followed by earlier ones grouped by date.
struct SessionList: View {
    @Environment(PhoneModel.self) private var model
    @Binding var column: NavigationSplitViewColumn
    @Binding var showsSettings: Bool
    private enum RenameTarget {
        case live
        case earlier(SessionStore.Summary)
    }

    @State private var query = ""
    @State private var pendingDelete: UUID?
    @State private var renamingTarget: RenameTarget?
    @State private var renameDraft = ""

    private var filteredEarlier: [SessionStore.Summary] {
        let liveID = model.transcript.id
        let earlier = model.store.summaries.filter { $0.id != liveID }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return earlier }
        return earlier.filter { summary in
            let title = summary.title.isEmpty ? PhoneModel.defaultTitle(summary.createdAt) : summary.title
            return title.localizedCaseInsensitiveContains(q) || summary.preview.localizedCaseInsensitiveContains(q)
        }
    }

    private var earlierSections: [(title: String, items: [SessionStore.Summary])] {
        let calendar = Calendar.current
        let locale = Localizer.shared.locale
        var sections: [(String, [SessionStore.Summary])] = []
        for item in filteredEarlier {
            let title: String
            if calendar.isDateInToday(item.createdAt) {
                title = tr("Today")
            } else if calendar.isDateInYesterday(item.createdAt) {
                title = tr("Yesterday")
            } else {
                title = item.createdAt.formatted(Date.FormatStyle(date: .long).locale(locale))
            }
            if sections.last?.0 == title {
                sections[sections.count - 1].1.append(item)
            } else {
                sections.append((title, [item]))
            }
        }
        return sections
    }

    private var liveMatchesQuery: Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let title = model.title(model.transcript)
        if title.localizedCaseInsensitiveContains(q) { return true }
        return model.transcript.lines.contains {
            $0.original.localizedCaseInsensitiveContains(q) || $0.translatedText.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        @Bindable var model = model
        let live = model.transcript
        List(selection: $model.selectedID) {
            if liveMatchesQuery {
                Section {
                    LiveSessionRow(transcript: live)
                        .tag(live.id)
                        .contextMenu {
                            Button(tr("Rename…"), systemImage: "pencil") {
                                renameDraft = model.title(live)
                                renamingTarget = .live
                            }
                            if !live.lines.isEmpty {
                                Button(tr("Copy Transcript"), systemImage: "doc.on.doc") {
                                    model.copy(live)
                                }
                            }
                        }
                }
            }
            ForEach(earlierSections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.items) { summary in
                        SessionRow(summary: summary)
                            .tag(summary.id)
                            .swipeActions {
                                Button(tr("Delete"), systemImage: "trash", role: .destructive) { pendingDelete = summary.id }
                            }
                            .contextMenu {
                                Button(tr("Continue"), systemImage: "play") {
                                    if !model.hasKey {
                                        showsSettings = true
                                        model.show(tr("Add your Soniox API key to start."))
                                    } else if let t = model.store.transcript(summary.id) {
                                        model.continueSession(t)
                                        column = .detail
                                    }
                                }
                                Button(tr("Rename…"), systemImage: "pencil") {
                                    renameDraft = summary.title.isEmpty ? PhoneModel.defaultTitle(summary.createdAt) : summary.title
                                    renamingTarget = .earlier(summary)
                                }
                                Button(tr("Copy Transcript"), systemImage: "doc.on.doc") {
                                    if let t = model.store.transcript(summary.id) { model.copy(t) }
                                }
                                Divider()
                                Button(tr("Delete…"), systemImage: "trash", role: .destructive) { pendingDelete = summary.id }
                            }
                            // On the row, so on iOS 26 the dialog points at the session being deleted.
                            .confirmationDialog(tr("Delete this session?"), isPresented: Binding(
                                get: { pendingDelete == summary.id }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                                Button(tr("Delete"), role: .destructive) {
                                    withAnimation(.smooth) { model.deleteSession(summary.id) }
                                    pendingDelete = nil
                                }
                            } message: {
                                Text(tr("The transcript will be removed from this device."))
                            }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: tr("Search sessions"))
        .overlay {
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !liveMatchesQuery, earlierSections.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle(Text(verbatim: "Luka"))
        .alert(tr("Rename…"), isPresented: Binding(
            get: { renamingTarget != nil },
            set: { if !$0 { renamingTarget = nil } }
        )) {
            TextField(tr("Title"), text: $renameDraft)
            Button(tr("Save")) {
                let trimmed = renameDraft.trimmingCharacters(in: .whitespaces)
                switch renamingTarget {
                case .live:
                    let t = model.transcript
                    t.title = trimmed == PhoneModel.defaultTitle(t) ? "" : trimmed
                    model.save(t)
                case .earlier(let summary):
                    if let t = model.store.transcript(summary.id) {
                        t.title = trimmed == PhoneModel.defaultTitle(t) ? "" : trimmed
                        model.save(t)
                    }
                case nil:
                    break
                }
                renamingTarget = nil
            }
            Button(tr("Cancel"), role: .cancel) { renamingTarget = nil }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { showsSettings = true } label: {
                    Label(tr("Settings"), systemImage: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if !model.hasKey {
                        showsSettings = true
                        model.show(tr("Add your Soniox API key to start."))
                    } else {
                        withAnimation(.smooth) {
                            model.newSession()
                            column = .detail
                        }
                    }
                } label: {
                    Label(tr("New Session"), systemImage: "square.and.pencil")
                }
            }
        }
    }
}

private struct LiveSessionRow: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript

    private var preview: String? {
        transcript.lines.first.map(\.primary).flatMap { $0.isEmpty ? nil : $0 }
    }

    var body: some View {
        let dotColor = model.status.dotColor
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(dotColor.opacity(0.18)).frame(width: 34, height: 34)
                Image(systemName: "mic.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(dotColor)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.title(transcript))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if let preview {
                    Text(model.isListening ? "\(model.status.label) · \(preview)" : preview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(model.isListening ? model.status.label : tr("Live session"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SessionRow: View {
    let summary: SessionStore.Summary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.title.isEmpty ? PhoneModel.defaultTitle(summary.createdAt) : summary.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(summary.updatedAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            if !summary.preview.isEmpty {
                Text(summary.preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }
}
