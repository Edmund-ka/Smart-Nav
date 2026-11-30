// AccessibilityCheckpoint.swift
//
// This file defines the accessibility checkpoints shown on the Simulation screen: stairs outside Boyd
// Hall, a group of people, uneven pavement, and the library's accessibility sign. These are authored
// examples for the presentation, not things a camera detected. Each checkpoint has a title, an SF
// Symbols icon, a sentence to speak, a note about where the information came from (a user-reported
// feature or a staged obstacle), and a fraction between 0 and 1 that says how far along the demo route
// it appears. For example, 0.27 means 27% of the way from Boyd Hall to the library. Using fractions
// instead of coordinates lets the markers be placed on any version of the demo line.

import Foundation

/// Authored presentation observations, not camera detections. Fractions place approximate markers on the demo line.
struct AccessibilityCheckpoint: Identifiable {
    let id: String
    let title: String
    let symbol: String  // SF Symbols icon name.
    let fraction: Double  // Position along the route, 0 (start) to 1 (end).
    let source: String  // Where the information came from, shown to keep the demo honest.
    let description: String  // The sentence spoken when the walker reaches it.

    static let examples: [Self] = [
        .init(
            id: "stairs", title: "Stairs outside Boyd Hall", symbol: "stairs", fraction: 0.025,
            source: "User-reported feature · approximate placement",
            description:
                "Stairs ahead. Watch your step."
        ),
        .init(
            id: "people", title: "Group of people", symbol: "person.3.fill", fraction: 0.27,
            source: "Staged obstacle · presentation only",
            description:
                "People ahead. Keep right."
        ),
        .init(
            id: "surface", title: "Uneven pavement", symbol: "exclamationmark.triangle.fill", fraction: 0.72,
            source: "Staged obstacle · presentation only",
            description: "Uneven pavement ahead. Step carefully."),
        .init(
            id: "door", title: "Library accessibility sign", symbol: "door.left.hand.open", fraction: 0.98,
            source: "User-reported feature · approximate placement",
            description:
                "Door accessibility sign on your right."
        ),
    ]
}
