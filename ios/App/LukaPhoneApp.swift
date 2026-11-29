import LukaKit
import SwiftUI

@main
struct LukaPhoneApp: App {
    @State private var model = PhoneModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .onChange(of: phase) { _, phase in model.scenePhaseChanged(phase) }
    }
}

struct RootView: View {
    @Environment(PhoneModel.self) private var model
    @State private var localizer = Localizer.shared
    @State private var showsSettings = false

    var body: some View {
        let showsWorkspace = model.hasKey || model.isPreviewing
        Group {
            ZStack {
                if showsWorkspace {
                    MainView(showsSettings: $showsSettings)
                        .transition(.opacity)
                } else {
                    OnboardingView()
                        .transition(.opacity)
                }
            }
            .id(localizer.language)
            .animation(.smooth, value: showsWorkspace)
        }
        .environment(\.locale, localizer.locale)
        .onChange(of: localizer.language) { _, _ in
            model.refreshPreviewForLanguageChange()
        }
        .sheet(isPresented: $showsSettings) {
            SettingsScreen()
                .environment(\.locale, localizer.locale)
        }
        .overlay(alignment: .top) { NoticeBanner() }
    }
}

struct MainView: View {
    @Environment(PhoneModel.self) private var model
    @Binding var showsSettings: Bool
    @State private var column = NavigationSplitViewColumn.detail

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            SessionList(column: $column, showsSettings: $showsSettings)
        } detail: {
            if let t = model.selectedTranscript {
                SessionScreen(transcript: t, showsSettings: $showsSettings)
                    .id(t.id)
            } else {
                ContentUnavailableView(tr("No Session"), systemImage: "text.bubble")
            }
        }
        #if DEBUG
        .onAppear {
            switch DebugLaunch.screen {
            case "settings": showsSettings = true
            case "sessions":
                // On a phone the split view shows the detail while anything is selected.
                column = .sidebar
                model.selectedID = nil
            default: break
            }
        }
        #endif
    }
}

struct NoticeBanner: View {
    @Environment(PhoneModel.self) private var model

    var body: some View {
        if let notice = model.notice {
            Text(notice)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: .capsule)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .padding(.top, 8)
                .padding(.horizontal, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { withAnimation(.smooth) { model.notice = nil } }
        }
    }
}
