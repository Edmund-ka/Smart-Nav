// CampusPhotoView.swift
//
// This file displays one of the campus photos bundled with the app (for example the overhead view of
// the route) on the Simulation screen. It looks up the PNG file by name in the app bundle, loads it,
// and scales it to fit without stretching. If the file is missing it shows a placeholder instead of
// crashing. The view conforms to `Equatable`, which lets SwiftUI compare the old and new versions and
// skip redrawing when only unrelated values change. That matters because the Simulation screen
// redraws many times a second while a walk plays back, and decoding a large photo on every frame would
// be slow. The `description` is read aloud by VoiceOver so blind users know what the photo shows.

import SwiftUI

/// Load a bundled image only when its name or description changes, not on every playback tick.
struct CampusPhotoView: View, Equatable {
    let name: String  // Image file name without the ".png" extension.
    let description: String  // VoiceOver description of the photo.
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"),
                let image = UIImage(contentsOfFile: url.path)
            {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ContentUnavailableView("Image unavailable", systemImage: "photo")
            }
        }.accessibilityLabel(description)
    }
}
