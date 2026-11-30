// PrimaryButton.swift
//
// This file defines `PrimaryButton`, the large pink button used for the main action on each screen,
// such as starting guidance or starting a recording. Using one shared component means the most
// important button always looks and feels the same: the same font, the same rounded shape, and the
// same size. It stretches to the full width of the screen and is at least 56 points tall, which is
// larger than Apple's recommended 44-point minimum, so it is easy to find and press for someone who
// cannot see the screen well. Because it uses a `Label` with a title and an icon, VoiceOver reads the
// title aloud as the button's name.

import SwiftUI

/// Gives the main action on every page the same type, shape, and touch target.
struct PrimaryButton: View {
    let title: String
    let icon: String  // SF Symbols name.
    var action: () -> Void  // The code to run when the button is tapped.
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.poppins(.headline, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(AppColors.ink).background(AppColors.accent, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)  // Plain style keeps the custom look instead of the default blue text.
    }
}
