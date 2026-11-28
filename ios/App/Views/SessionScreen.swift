import LukaKit
import SwiftUI

/// One session: its transcript, and for the live one, the controls.
struct SessionScreen: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript
    @State private var showsLanguages = false
    @State private var showsCaptions = false
    @State private var editingSpeaker: SpeakerRef?
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var confirmingDelete = false

    private var isLive: Bool { model.isLive(transcript) }

    var body: some View {
        TranscriptScroll(transcript: transcript, isLive: isLive) { editingSpeaker = SpeakerRef(id: $0) }
            .safeAreaInset(edge: .bottom) {
                if isLive {
                    ControlBar(showsLanguages: $showsLanguages, showsCaptions: $showsCaptions)
                } else {
                    ArchivedBar(transcript: transcript)
                }
            }
            .navigationTitle(model.title(transcript))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(isPresented: $showsLanguages) { LanguageSheet() }
            .sheet(item: $editingSpeaker) { ref in
                SpeakerSheet(transcript: transcript, id: ref.id)
            }
            .fullScreenCover(isPresented: $showsCaptions) { CaptionsScreen() }
            .alert(tr("Rename…"), isPresented: $renaming) {
                TextField(tr("Title"), text: $newTitle)
                Button(tr("Save")) {
                    let trimmed = newTitle.trimmingCharacters(in: .whitespaces)
                    transcript.title = trimmed == PhoneModel.defaultTitle(transcript) ? "" : trimmed
                    model.store.save(transcript)
                }
                Button(tr("Cancel"), role: .cancel) {}
            }
            .onDisappear { if !isLive { model.store.save(transcript) } }
            #if DEBUG
            .onAppear {
                guard isLive else { return }
                switch DebugLaunch.screen {
                case "captions": showsCaptions = true
                case "languages": showsLanguages = true
                case "delete": Task { confirmingDelete = true }
                default: break
                }
            }
            #endif
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button(tr("Rename…"), systemImage: "pencil") {
                    newTitle = model.title(transcript)
                    renaming = true
                }
                Section {
                    ShareLink(item: model.markdown(transcript),
                              subject: Text(model.title(transcript))) {
                        Label(tr("Share Transcript…"), systemImage: "square.and.arrow.up")
                    }
                    Button(tr("Copy Transcript"), systemImage: "doc.on.doc") { model.copy(transcript) }
                }
                .disabled(transcript.lines.isEmpty)
                Section {
                    @Bindable var model = model
                    Toggle(isOn: $model.showsOriginal) { Label(tr("Show Original"), systemImage: "text.quote") }
                    if !transcript.visibleSpeakers.isEmpty {
                        Menu {
                            ForEach(transcript.visibleSpeakers) { speaker in
                                Button(model.speakerName(speaker.id, in: transcript)) { editingSpeaker = SpeakerRef(id: speaker.id) }
                            }
                        } label: {
                            Label(tr("Speakers"), systemImage: "person.2")
                        }
                    }
                }
                Section {
                    if isLive, transcript.hasStarted {
                        Button(tr("Finish Session"), systemImage: "checkmark.circle") {
                            withAnimation(.smooth) { model.newSession() }
                        }
                    }
                    Button(tr("Delete…"), systemImage: "trash", role: .destructive) { confirmingDelete = true }
                }
            } label: {
                Label(tr("More"), systemImage: "ellipsis.circle")
            }
            // On the menu button, so on iOS 26 the dialog points at it rather than the middle of the screen.
            .confirmationDialog(tr("Delete this session?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("Delete"), role: .destructive) { withAnimation(.smooth) { model.deleteSession(transcript.id) } }
            } message: {
                Text(tr("The transcript will be removed from this device."))
            }
        }
    }
}

struct SpeakerRef: Identifiable {
    let id: SpeakerID
}

/// The bottom of a saved session: listen into it again.
private struct ArchivedBar: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript

    var body: some View {
        HStack(spacing: 12) {
            if model.isListening {
                Button { withAnimation(.smooth) { model.selectedID = model.transcript.id } } label: {
                    Label(tr("Back to Live Session"), systemImage: "dot.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else {
                Button { withAnimation(.smooth) { model.continueSession(transcript) } } label: {
                    Label(tr("Continue"), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}
