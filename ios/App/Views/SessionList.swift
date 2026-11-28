import LukaKit
import SwiftUI

/// Every session, the live one first.
struct SessionList: View {
    @Environment(PhoneModel.self) private var model
    @Binding var showsSettings: Bool
    @State private var pendingDelete: UUID?

    var body: some View {
        @Bindable var model = model
        let live = model.transcript
        List(selection: $model.selectedID) {
            Section {
                LiveSessionRow(transcript: live)
                    .tag(live.id)
            }
            let earlier = model.store.summaries.filter { $0.id != live.id }
            if !earlier.isEmpty {
                Section(tr("Earlier")) {
                    ForEach(earlier) { summary in
                        SessionRow(summary: summary)
                            .tag(summary.id)
                            .swipeActions {
                                Button(tr("Delete"), systemImage: "trash", role: .destructive) { pendingDelete = summary.id }
                            }
                            .contextMenu {
                                if let t = model.store.transcript(summary.id) {
                                    Button(tr("Continue"), systemImage: "play") { model.continueSession(t) }
                                    Button(tr("Copy Transcript"), systemImage: "doc.on.doc") { model.copy(t) }
                                }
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
        .navigationTitle(Text(verbatim: "Luka"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { showsSettings = true } label: {
                    Label(tr("Settings"), systemImage: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(.smooth) { model.newSession() } } label: {
                    Label(tr("New Session"), systemImage: "square.and.pencil")
                }
            }
        }
    }
}

private struct LiveSessionRow: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript

    var body: some View {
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
                Text(model.isListening ? model.status.label : tr("Live session"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    private var dotColor: Color {
        switch model.status {
        case .live: .red
        case .error: .orange
        case .connecting, .reconnecting, .standby, .paused: .yellow
        case .idle: .secondary
        }
    }
}

private struct SessionRow: View {
    let summary: SessionStore.Summary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.title.isEmpty ? summary.createdAt.formatted(date: .abbreviated, time: .shortened) : summary.title)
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
