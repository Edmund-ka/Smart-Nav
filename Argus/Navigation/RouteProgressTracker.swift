// RouteProgressTracker.swift
//
// Works out where the walker is along the route from each GPS reading. This is "map matching": the
// reading is projected onto the route polyline (the closest point on the line), which gives two numbers:
//
//   • distance traveled: how far along the route that closest point is, measured from the start;
//   • distance from route: how far the reading is from that closest point (used for off-route checks).
//
// The projection itself is `MapGeometry.project`, which converts each short segment into local metres
// and uses the vector projection t = ((P − A) · (B − A)) / |B − A|², clamped to the segment.
//
// Three safeguards make this reliable outdoors:
//   1. Windowed search. After the first match, only the stretch of route from 20 m behind to 40 m ahead
//      of the current estimate is searched (the window grows if fixes are spaced out in time). Without
//      this, a route that runs along both sides of a quad, crosses itself, or doubles back would let a
//      noisy fix "teleport" progress to the wrong part of the route.
//   2. Corridor check. Progress only moves when the reading is within the off-route distance of the
//      line and accurate enough to use; a reading far away cannot drag progress along.
//   3. Jitter tolerance. GPS often wobbles backwards by a few metres while standing still. Small
//      backward moves are ignored; larger ones are accepted because the walker really turned back.
//
// From the distance traveled it then finds the next maneuver: the first step (after the departure step)
// whose maneuver point is still ahead, or within a few metres behind so "Turn left" stays on screen
// while the walker is at the corner.

import Foundation

/// A snapshot of progress along the route, produced for every processed reading.
struct RouteProgress: Equatable {
    var distanceTraveled: Double
    var distanceRemaining: Double
    /// Distance between the reading and the relevant part of the route. Nil before any reading.
    var distanceFromRoute: Double?
    /// Index into `NavigationRoute.steps` of the next maneuver, or nil when none remain.
    var upcomingStepIndex: Int?
    /// Metres along the route until that maneuver (until the end of the route when none remain).
    var distanceToManeuver: Double
    /// Remaining walking time in seconds, at the route's pace.
    var timeRemaining: Double
    /// The reading's closest point on the route, for drawing the walked part of the line.
    var snappedCoordinate: MapCoordinate?
}

struct RouteProgressTracker {
    let route: NavigationRoute
    let configuration: NavigationConfiguration
    private(set) var distanceTraveled = 0.0
    /// True after the first reading has been matched; before that the whole route is searched.
    private(set) var hasMatched = false
    private var lastMatchTime: Date?

    init(route: NavigationRoute, configuration: NavigationConfiguration = .standard) {
        self.route = route
        self.configuration = configuration
    }

    /// Progress before any reading: at the route start.
    var initialProgress: RouteProgress { snapshot(distanceFromRoute: nil, snapped: route.coordinates.first) }

    /// Matches one reading to the route and returns the updated progress.
    mutating func update(with sample: LocationSample) -> RouteProgress {
        guard route.coordinates.count >= 2 else { return initialProgress }

        // 1. Decide which part of the route the walker could plausibly be on.
        var window: ClosedRange<Double>?
        if hasMatched, let lastMatchTime {
            let elapsed = max(0, sample.timestamp.timeIntervalSince(lastMatchTime))
            // Allow for walking at a brisk pace since the last match, capped so a long GPS gap cannot
            // open the window to the whole route.
            let ahead = configuration.matchAheadDistance + min(configuration.maximumWalkingSpeed * elapsed, 150)
            let lower = max(0, distanceTraveled - configuration.matchBehindDistance)
            window = lower...min(route.distance, distanceTraveled + ahead)
        }

        guard let projection = MapGeometry.project(sample.coordinate, onto: route.coordinates, within: window) else {
            return initialProgress
        }

        // 2. Only a reasonably accurate reading inside the route corridor may move progress.
        let usable =
            sample.horizontalAccuracy >= 0 && sample.horizontalAccuracy <= configuration.maximumUsableAccuracy
            && projection.distance <= configuration.offRouteDistance
        if usable {
            let measured = projection.progress
            // 3. Ignore small backward wobbles; accept forward moves and genuine backtracking.
            if measured >= distanceTraveled || distanceTraveled - measured > configuration.progressJitterDistance {
                distanceTraveled = measured
            }
            hasMatched = true
            lastMatchTime = sample.timestamp
        }
        return snapshot(distanceFromRoute: projection.distance, snapped: usable ? projection.coordinate : nil)
    }

    /// Builds the progress snapshot for the current `distanceTraveled`.
    func snapshot(distanceFromRoute: Double?, snapped: MapCoordinate?) -> RouteProgress {
        let remaining = max(0, route.distance - distanceTraveled)
        let upcoming = upcomingStepIndex(at: distanceTraveled)
        let toManeuver = upcoming.map { max(0, route.steps[$0].maneuverDistance - distanceTraveled) } ?? remaining
        return RouteProgress(
            distanceTraveled: distanceTraveled,
            distanceRemaining: remaining,
            distanceFromRoute: distanceFromRoute,
            upcomingStepIndex: upcoming,
            distanceToManeuver: toManeuver,
            timeRemaining: remaining / route.walkingSpeed(default: configuration.defaultWalkingSpeed),
            snappedCoordinate: snapped)
    }

    /// The first step after the departure step whose maneuver has not been completed yet.
    /// Steps with no text (MapKit's departure step) are never shown as an upcoming maneuver.
    func upcomingStepIndex(at traveled: Double) -> Int? {
        route.steps.indices.first { index in
            index > 0 && !route.steps[index].instruction.isEmpty
                && traveled < route.steps[index].maneuverDistance + configuration.maneuverCompletionDistance
        }
    }
}
