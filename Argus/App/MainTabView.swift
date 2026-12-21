// MainTabView.swift
//
// This file is the root screen of the app. It holds a SwiftUI `TabView` containing the four main
// screens (Home, Simulate, Record, Profile) and shows the custom `AppTabBar` at the bottom instead of
// the system tab bar. It also creates the three shared data objects that several screens need: the
// profile photo store, the campus map store, and the walk recorder. They are created here with
// `@StateObject`, so they live as long as the app does and are not lost when the user switches tabs,
// and they are passed down to every screen with `.environmentObject`. The view also applies the app's
// font, colors, and light appearance to everything inside it, and it stops a walk recording safely if
// the app is sent to the background. In debug builds, a launch argument can open a specific tab, which
// is useful for automated screenshots in the simulator.

import SwiftUI

/// Owns shared profile and recording state so switching tabs does not lose a walk.
struct MainTabView: View {
    // `@State` stores simple values owned by this view; `@StateObject` creates and owns a reference
    // object once, keeping it alive across redraws.
    @State private var selection: AppTab = .home
    @StateObject private var profile = ProfilePhotoStore()
    @StateObject private var maps = CampusMapStore()
    @StateObject private var recorder = WalkRecorder()
    // Whether the app is active, inactive, or in the background.
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Lets simulator checks open a tab without changing the normal Home launch.
        // `#if DEBUG` means this code is only compiled into development builds, never the release app.
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            // Look for "--preview-tab <name>" in the launch arguments.
            if let index = arguments.firstIndex(of: "--preview-tab"), arguments.indices.contains(index + 1) {
                let tabs: [String: AppTab] = [
                    "home": .home, "simulate": .simulate, "record": .record, "profile": .profile,
                ]
                // `_selection` is the underlying State wrapper; setting it here chooses the first tab shown.
                _selection = State(initialValue: tabs[arguments[index + 1]] ?? .home)
            }
        #endif
    }

    var body: some View {
        // `$selection` passes a binding so the TabView and the custom tab bar share the same value.
        TabView(selection: $selection) {
            // Each screen hides the system tab bar; `.tag` links it to an AppTab value.
            HomeView(selectedTab: $selection)
                .toolbarVisibility(.hidden, for: .tabBar).tag(AppTab.home)
            WalkSimulatorView(isTabSelected: selection == .simulate)
                .toolbarVisibility(.hidden, for: .tabBar).tag(AppTab.simulate)
            WalkRecordingView()
                .toolbarVisibility(.hidden, for: .tabBar).tag(AppTab.record)
            ProfileView()
                .toolbarVisibility(.hidden, for: .tabBar).tag(AppTab.profile)
        }
        // Home already owns its tab row inside the bottom card.
        // For the other tabs, place the custom tab bar in the bottom safe area on an opaque background.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selection != .home {
                AppTabBar(selection: $selection)
                    .padding(.bottom, 3)
                    .background(Color.white.ignoresSafeArea(edges: .bottom))
                    .overlay(alignment: .top) { Divider() }
            }
        }
        // App-wide styling, inherited by every child view.
        .font(.poppins(.body))
        .foregroundStyle(AppColors.ink)
        .preferredColorScheme(.light)
        .tint(AppColors.ink)
        // Share the three data objects with every screen below.
        .environmentObject(profile)
        .environmentObject(recorder)
        .environmentObject(maps)
        // If the app goes to the background during a recording, stop and save the recording.
        .onChange(of: scenePhase) {
            if scenePhase == .background, recorder.recording { recorder.stop() }
        }
    }
}

// Shows this view in Xcode's live preview canvas.
#Preview { MainTabView() }
