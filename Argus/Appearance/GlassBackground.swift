// GlassBackground.swift
//
// This file provides the frosted "glass" background used behind the tab bar and floating cards. It is
// a generic view: it accepts any shape (a rectangle, a rounded rectangle, a capsule) and fills that
// shape with Apple's glass effect tinted with the app's light blue. It respects two accessibility
// settings. If the user has turned on Reduce Transparency or Increase Contrast, it draws a solid light
// blue fill instead, because see-through backgrounds make text harder to read for people with low
// vision. The background is purely decorative, so it ignores touches and is hidden from VoiceOver.
// The file also adds `glassListCanvas()`, a helper that gives every list screen the same soft
// gradient background.

import SwiftUI

/// A decorative backing. The controls above it retain their native hit targets and labels.
// `<S: InsettableShape>` is a generic parameter: S can be any shape type that supports insetting.
struct GlassBackground<S: InsettableShape>: View {
    var shape: S
    // Read the user's accessibility settings from the environment.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // `Group` lets the two branches of the `if` be treated as one view.
        Group {
            if reduceTransparency || contrast == .increased {
                shape.fill(AppColors.mist)  // Solid, high-legibility fallback.
            } else {
                shape.fill(.clear)
                    .glassEffect(.regular.tint(AppColors.mist.opacity(0.75)), in: shape)
            }
        }
        .allowsHitTesting(false)  // Taps pass through to the controls on top.
        .accessibilityHidden(true)
    }
}

extension View {
    /// One shared background keeps all grouped lists consistent with the sketch palette.
    func glassListCanvas() -> some View {
        // Hide the list's default grey background so the gradient shows through.
        scrollContentBackground(.hidden)
            .background(
                // Diagonal gradient from light blue, through white, to a faint pink.
                LinearGradient(
                    colors: [
                        AppColors.mist,
                        Color.white,
                        AppColors.accent.opacity(0.12),
                    ], startPoint: .topLeading, endPoint: .bottomTrailing
                ).ignoresSafeArea())
    }
}
