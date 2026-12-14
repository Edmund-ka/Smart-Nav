// AppColors.swift
//
// This file defines the app's color palette in one place so every screen uses exactly the same
// colors. The colors come from the approved design sketch: a light blue "mist" for backgrounds, a deep
// navy "ink" for text and icons, a slightly lighter "secondary ink" for smaller supporting text, and a
// pink "accent" for primary buttons and map pins. Colors are written as red, green, and blue values
// from 0 to 255 divided by 255, because SwiftUI's `Color` expects values between 0 and 1. The dark
// navy on light blue gives strong contrast, which matters for users with low vision.

import SwiftUI

/// Colors from the approved sketch. Secondary ink keeps smaller text readable.
// An enum with no cases is used as a namespace: it groups constants and cannot be instantiated.
enum AppColors {
    static let mist = Color(red: 219 / 255, green: 242 / 255, blue: 252 / 255)  // Light blue background.
    static let ink = Color(red: 7 / 255, green: 45 / 255, blue: 80 / 255)  // Dark navy text.
    static let secondaryInk = Color(red: 53 / 255, green: 86 / 255, blue: 111 / 255)  // Supporting text.
    static let accent = Color(red: 254 / 255, green: 92 / 255, blue: 141 / 255)  // Pink highlight.
    static let warning = Color(red: 0.93, green: 0.45, blue: 0.13)  // Orange: obstacles and cautions.
    static let success = Color(red: 0.11, green: 0.6, blue: 0.4)  // Green: completed states.
}
