// ProfilePhotoStore.swift
//
// This file saves and loads the user's profile photo. The photo is stored only on the iPhone, in the
// app's Application Support folder; there is no account and nothing is uploaded. When the user picks a
// new photo, it is resized and cropped to a 512 by 512 pixel square before saving. The cropping uses an
// "aspect fill" calculation: the image is scaled so its shorter side fills the square, then centred so
// the excess is trimmed evenly from both sides. The result is saved as a compressed JPEG. Keeping the
// file small means a large camera photo does not have to be decoded every time the screen draws.
// Passing nil removes the saved photo. As an `ObservableObject`, it lets every screen showing the
// photo update as soon as it changes.

import Combine
import SwiftUI

/// Persists one local profile photo. There is no account or remote upload.
final class ProfilePhotoStore: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published var photoError: String?
    private let url = URL.applicationSupportDirectory.appending(path: "profile.jpg")

    // Load any previously saved photo when the app starts.
    init() {
        if let data = try? Data(contentsOf: url) { image = UIImage(data: data) }
    }

    /// Crop to a small square before saving, so full camera images are not repeatedly decoded.
    func setPhoto(_ data: Data?) {
        do {
            if let data {
                guard let original = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                // Draw into a new 512×512 canvas.
                let renderer = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512))
                let resized = renderer.image { _ in
                    // The larger of the two scale factors makes the image cover the whole square.
                    let scale = max(512 / original.size.width, 512 / original.size.height)
                    let width = original.size.width * scale
                    let height = original.size.height * scale
                    // Negative x or y offsets centre the image so the overflow is cropped evenly.
                    original.draw(in: CGRect(x: (512 - width) / 2, y: (512 - height) / 2, width: width, height: height))
                }
                // 0.85 quality gives a small file with little visible loss.
                guard let jpeg = resized.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try jpeg.write(to: url, options: .atomic)
                image = resized
            } else {
                // nil means "remove photo".
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                image = nil
            }
            photoError = nil
        } catch { photoError = "Your photo could not be saved. Please try again." }
    }
}
