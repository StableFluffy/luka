import LukaKit
import SwiftUI

/// One session: its transcript, and for the live one, the controls.
struct SessionScreen: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript
    @Binding var showsSettings: Bool
    @State private var showsLanguages = false
    @State private var showsCaptions = false
    @State private var editingSpeaker: SpeakerRef?
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var confirmingDelete = false
    @State private var pip = CaptionPiP.shared

    private var isLive: Bool { model.isLive(transcript) }

    var body: some View {
        TranscriptScroll(transcript: transcript, isLive: isLive) { editingSpeaker = SpeakerRef(id: $0) }
            .safeAreaInset(edge: .bottom) {
                if isLive {
                    ControlBar(showsLanguages: $showsLanguages, showsCaptions: $showsCaptions, showsSettings: $showsSettings)
                } else {
                    ArchivedBar(transcript: transcript, showsSettings: $showsSettings)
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
                    model.save(transcript)
                }
                Button(tr("Cancel"), role: .cancel) {}
            }
            .onDisappear {
                if !isLive { model.save(transcript) }
            }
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
                    Toggle(isOn: $model.showsOriginal) { Label(tr("Show Original"), systemImage: "character.bubble") }
                    if !transcript.visibleSpeakers.isEmpty {
                        Menu {
                            ForEach(transcript.visibleSpeakers) { speaker in
                                Button(model.speakerName(speaker.id, in: transcript)) { editingSpeaker = SpeakerRef(id: speaker.id) }
                            }
                        } label: {
                            Label(tr("Speakers"), systemImage: "person.2")
                        }
                    }
                    if isLive, CaptionPiP.isSupported {
                        Button(tr("Captions over other apps"), systemImage: pip.isActive ? "pip.exit" : "pip.enter") {
                            pip.toggle()
                        }
                    }
                }
                Section {
                    if model.isSample(transcript) {
                        Button(tr("Back to Setup"), systemImage: "arrow.uturn.backward") {
                            model.exitPreview()
                        }
                    } else if transcript.hasStarted || !isLive {
                        Button(tr("New Session"), systemImage: "square.and.pencil") {
                            if !model.hasKey {
                                showsSettings = true
                                model.show(tr("Add your Soniox API key to start."))
                            } else {
                                withAnimation(.smooth) { model.newSession() }
                            }
                        }
                    }
                    Button(tr("Settings"), systemImage: "gearshape") {
                        showsSettings = true
                    }
                }
                Section {
                    Button(tr("Delete…"), systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .disabled(model.isSample(transcript) || (isLive && transcript.lines.isEmpty && !model.store.isSaved(transcript.id)))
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

/// The bottom of a saved session: pick it back up, return to the live one, or start fresh.
private struct ArchivedBar: View {
    @Environment(PhoneModel.self) private var model
    let transcript: Transcript
    @Binding var showsSettings: Bool

    var body: some View {
        LukaGlassContainer(spacing: 10) {
            HStack(spacing: 10) {
                if model.isListening {
                    Button { withAnimation(.smooth) { model.selectedID = model.transcript.id } } label: {
                        Label(tr("Back to Live Session"), systemImage: "dot.radiowaves.left.and.right")
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 20)
                            .frame(height: 50)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .lukaGlass(.regular.tint(.red).interactive(), in: .capsule)
                } else {
                    Button {
                        if !model.hasKey {
                            showsSettings = true
                            model.show(tr("Add your Soniox API key to start."))
                        } else {
                            withAnimation(.smooth) { model.continueSession(transcript) }
                        }
                    } label: {
                        Label(tr("Continue"), systemImage: "mic.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 20)
                            .frame(height: 50)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .lukaGlass(.regular.tint(.accentColor).interactive(), in: .capsule)

                    Button {
                        if !model.hasKey {
                            showsSettings = true
                            model.show(tr("Add your Soniox API key to start."))
                        } else {
                            withAnimation(.smooth) { model.newSession() }
                        }
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 50, height: 50)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .lukaGlass(.regular.interactive(), in: .circle)
                    .accessibilityLabel(tr("New Session"))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}
