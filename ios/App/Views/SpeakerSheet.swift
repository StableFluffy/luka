import LukaKit
import SwiftUI

/// Rename, recolor and merge one speaker. Edits apply as you type.
struct SpeakerSheet: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let transcript: Transcript
    let id: SpeakerID
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let speaker = transcript.speaker(id) {
                    Section {
                        TextField(String(format: tr("Speaker %d"), speaker.ordinal), text: Binding(
                            get: { transcript.speaker(id)?.name ?? "" },
                            set: { transcript.rename(id, to: $0) }))
                            .font(.title3.weight(.semibold))
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit { save() }
                        HStack(spacing: 4) {
                            ForEach(SpeakerPalette.colors.indices, id: \.self) { i in
                                Button { withAnimation(.smooth) { transcript.recolor(id, to: i) } } label: {
                                    Circle()
                                        .fill(SpeakerPalette.colors[i])
                                        .frame(width: 26, height: 26)
                                        .overlay {
                                            if i == speaker.colorIndex {
                                                Circle().strokeBorder(.white, lineWidth: 2.5).padding(4)
                                            }
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(verbatim: "\(i + 1)"))
                                .accessibilityAddTraits(i == speaker.colorIndex ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    let others = transcript.visibleSpeakers.filter { $0.id != speaker.id }
                    if !others.isEmpty {
                        Section {
                            ForEach(others) { other in
                                Button {
                                    withAnimation(.smooth) { transcript.merge(id, into: other.id) }
                                    save()
                                } label: {
                                    Label {
                                        Text(model.speakerName(other.id, in: transcript))
                                    } icon: {
                                        Circle().fill(SpeakerPalette.color(other.colorIndex)).frame(width: 10, height: 10)
                                    }
                                }
                            }
                        } header: {
                            Text(tr("Same person as…"))
                        } footer: {
                            Text(tr("Merge when one voice was split into two speakers."))
                        }
                    }
                }
            }
            .navigationTitle(tr("Rename speaker"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done"), action: save)
                }
            }
            .onAppear { focused = true }
            .onDisappear { model.store.save(transcript) }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        model.store.save(transcript)
        dismiss()
    }
}
