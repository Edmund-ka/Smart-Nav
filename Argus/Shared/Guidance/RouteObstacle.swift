// RouteObstacle.swift
//
// This file defines staged obstacles used to demonstrate how future camera-based obstacle detection
// would sound and look during a walk. They are not real detections. They are three hand-placed
// examples (stairs going down at Boyd Hall, a patch of uneven pavement, and the library's accessible
// door button) whose positions come from the November 16 field visit. Each obstacle stores its
// location, a title and icon for the screen, how early it should be announced, and a closure that
// builds the spoken alert from the remaining distance. `placed(on:)` snaps each obstacle onto a given
// route and keeps only those within 6 metres of it, recording how far along the route each one is.
// The navigation session only uses these during simulated walks, never for live GPS or replays.

import Foundation

/// A staged obstacle that shows how camera-based obstacle detection would sound and look during a
/// walk. These are authored presentation examples placed from the November 16 field visit, not
/// detections, so the session only uses them in simulated walks.
struct RouteObstacle: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let icon: String  // SF Symbols icon name shown in the banner.
    let coordinate: MapCoordinate
    /// How far before the obstacle the alert is spoken.
    let alertMeters: Double
    /// Builds the spoken alert from the distance remaining when it is detected.
    // A closure taking whole metres and returning a sentence. `@Sendable` marks it safe to share
    // between concurrent tasks, which Swift requires for a value stored in a shared static constant.
    let spoken: @Sendable (Int) -> String
    /// Metres along the route, filled in once the obstacle is placed on a particular route.
    var meters = 0.0

    // Closures cannot be compared, so equality is defined by hand using only the ID and position.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.meters == rhs.meters }

    // The three staged obstacles for the Boyd Hall to Library route.
    static let boydToLibrary: [Self] = [
        .init(
            id: "obstacle-boyd-stairs", title: "Stairs detected", detail: "Going down · find the first step",
            icon: "figure.stairs", coordinate: MapCoordinate(latitude: 36.1654294, longitude: -86.8275714),
            alertMeters: 8,
            // `$0` is the closure's first argument: the remaining distance in metres.
            spoken: {
                "Obstacle detected. Stairs going down, about \($0) meters ahead. Slow down and find the first step."
            }
        ),
        .init(
            id: "obstacle-uneven-pavement", title: "Uneven pavement", detail: "Detected ahead · step carefully",
            icon: "exclamationmark.triangle.fill",
            coordinate: MapCoordinate(latitude: 36.1654226, longitude: -86.8286522), alertMeters: 12,
            spoken: { "Obstacle detected. Uneven pavement about \($0) meters ahead. Step carefully." }
        ),
        .init(
            id: "obstacle-library-door-button", title: "Door button on your right",
            detail: "Accessible entrance · press to open", icon: "door.left.hand.open",
            coordinate: MapCoordinate(latitude: 36.1658098, longitude: -86.8283436), alertMeters: 18,
            // `_ in` ignores the distance because this message does not mention it.
            spoken: { _ in "Library entrance ahead. The accessible door button is on your right." }
        ),
    ]

    /// Keeps only obstacles that lie on this route, ordered by their distance along it.
    static func placed(on path: [MapCoordinate], from candidates: [Self] = boydToLibrary) -> [Self] {
        candidates.compactMap { obstacle in
            // Project the obstacle onto the route; discard it if it is more than 6 m from the path.
            guard let projection = MapGeometry.project(obstacle.coordinate, onto: path), projection.distance <= 6
            else { return nil }
            var placed = obstacle
            placed.meters = projection.progress  // Remember how far along the route it is.
            return placed
        }
        .sorted { $0.meters < $1.meters }
    }
}
