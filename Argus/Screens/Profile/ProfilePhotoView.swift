// ProfilePhotoView.swift
//
// This file draws the user's profile photo as a circle, at any size the caller asks for. It reads the
// photo from the shared `ProfilePhotoStore`. If the user has not chosen a photo, it shows a generic
// person silhouette in the app's colors instead. The same view is reused on the Home screen (small,
// as a button that opens the profile) and on the Profile screen (large), so the photo always looks the
// same. It is hidden from VoiceOver because the button that contains it already has a spoken label.

import SwiftUI

/// Reuses the same local profile photo (or silhouette) on Home and Profile.
struct ProfilePhotoView: View {
    @EnvironmentObject private var profile: ProfilePhotoStore
    var size: CGFloat = 48  // Diameter in points.
    var body: some View {
        Group {
            if let image = profile.image {
                // Fill the frame completely; any overflow is clipped by the circle below.
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                // Two-color SF Symbol: navy person on a light pink circle.
                Image(systemName: "person.crop.circle.fill").resizable()
                    .foregroundStyle(AppColors.ink, AppColors.accent.opacity(0.3))
            }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}
