// AppTabBar.swift
//
// This file draws the custom tab bar at the bottom of the app, replacing the standard iOS tab bar so
// it can match the app's design. It shows four buttons (Home, Simulate, Record, Profile), each with an
// SF Symbols icon and a label. The selected tab gets a filled icon, bold text, and full-strength color.
// The Record tab's label changes to "Recording" while a walk is being captured, which it learns from
// the shared `WalkRecorder`. It is built with accessibility in mind: each button is at least 48 points
// tall, has a VoiceOver label such as "Home tab", is marked as selected for VoiceOver, and hides the
// text labels at the largest accessibility text sizes so the icons do not get squeezed.

import SwiftUI

/// Shared bottom navigation. Home embeds it inside its card; other tabs use a bottom inset.
struct AppTabBar: View {
    // `@Binding` is a two-way connection to the selected tab owned by `MainTabView`;
    // changing it here switches the tab there.
    @Binding var selection: AppTab
    // The shared recorder object, provided further up the view tree with `.environmentObject`.
    @EnvironmentObject private var recorder: WalkRecorder
    // The user's text size setting, read from the SwiftUI environment.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // `spacing: 0` with `maxWidth: .infinity` buttons gives four equal-width tabs.
        HStack(spacing: 0) {
            tabButton(.home, "Home", "location.north")
            tabButton(.simulate, "Simulate", "map")
            tabButton(.record, recorder.recording ? "Recording" : "Record", "record.circle")
            tabButton(.profile, "Profile", "person.crop.circle")
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 0)
    }

    // Builds one tab button. `some View` means "a specific view type the compiler works out".
    private func tabButton(_ tab: AppTab, _ title: String, _ symbol: String) -> some View {
        let selected = selection == tab
        return Button {
            selection = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .symbolVariant(selected ? .fill : .none)  // Filled icon for the selected tab.
                    .font(.title3)
                // At accessibility text sizes the label would not fit, so only the icon is shown.
                if !dynamicTypeSize.isAccessibilitySize {
                    Text(title).font(.poppins(.caption2, weight: selected ? .semibold : .regular))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)  // Large touch target.
            .foregroundStyle(AppColors.ink.opacity(selected ? 1 : 0.7))
            .contentShape(Rectangle())  // Makes the whole rectangle tappable, not just the icon and text.
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) tab")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}
