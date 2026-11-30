// AppFonts.swift
//
// This file sets up the Poppins font used throughout the app. The font files are bundled inside the
// app, so `registerFonts` uses Apple's Core Text framework to register them when the app starts; this
// way the design works without downloading anything. It also tells the standard UIKit navigation bars
// and segmented controls to use Poppins, since those system controls do not pick up SwiftUI font
// settings on their own. The `Font.poppins` helper lets SwiftUI views ask for Poppins by iOS text style
// (title, headline, body, caption, and so on). Every size is tied to a text style, so the text still
// grows or shrinks with the user's Dynamic Type setting, an important accessibility feature for
// low-vision users who enlarge text.

import CoreText
import SwiftUI

/// Registers Poppins once and applies it to native navigation and segmented controls.
enum AppFonts {
    static func registerFonts() {
        // Bundle the actual font so the design also works without an internet connection.
        for weight in ["Regular", "SemiBold", "Bold"] {
            if let url = Bundle.main.url(forResource: "Poppins-\(weight)", withExtension: "ttf") {
                // `.process` scope: the font is available to this app only, for as long as it runs.
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        // `appearance()` changes the default look of every navigation bar created afterwards.
        let navigation = UINavigationBar.appearance()
        navigation.largeTitleTextAttributes = [
            .font: scaledFont("Poppins-Bold", size: 34, style: .largeTitle), .foregroundColor: UIColor(AppColors.ink),
        ]
        navigation.titleTextAttributes = [
            .font: scaledFont("Poppins-SemiBold", size: 17, style: .headline),
            .foregroundColor: UIColor(AppColors.ink),
        ]
        UISegmentedControl.appearance().setTitleTextAttributes(
            [
                .font: scaledFont("Poppins-SemiBold", size: 13, style: .footnote)
            ], for: .normal)
    }

    // Creates a UIKit font that scales with Dynamic Type. If the font file failed to load, the
    // system font is used instead (`??` provides the fallback).
    private static func scaledFont(_ name: String, size: CGFloat, style: UIFont.TextStyle) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(name: name, size: size) ?? .systemFont(ofSize: size))
    }
}

// An extension adds new functionality to an existing type; here, a Poppins helper on SwiftUI's `Font`.
extension Font {
    /// Match iOS text styles while allowing Dynamic Type to scale the bundled font.
    static func poppins(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        // Base point sizes match Apple's default sizes for each text style.
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline, .body: size = 17
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        case .caption: size = 12
        case .caption2: size = 11
        // Handles any text style Apple adds in a future iOS version.
        @unknown default: size = 17
        }
        // Only three font files are bundled, so each requested weight is mapped to the closest one.
        let face =
            weight == .bold || weight == .heavy
            ? "Bold" : weight == .semibold || weight == .medium ? "SemiBold" : "Regular"
        // `relativeTo:` is what makes the custom font scale with the user's text-size setting.
        return .custom("Poppins-\(face)", size: size, relativeTo: style)
    }
}
