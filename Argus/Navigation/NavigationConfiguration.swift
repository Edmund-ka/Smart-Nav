// NavigationConfiguration.swift
//
// Every tuning number used by live MapKit navigation lives here, so field testing can adjust one file
// instead of hunting through screens and services. The values are starting points for walking tests
// on Tennessee State University's campus, not calibrated safety limits. The navigation engine, the
// progress tracker, the off-route detector, the arrival detector and the spoken-instruction planner
// all receive the same `NavigationConfiguration`, so a test can build one with different numbers and
// exercise the exact same code the app runs.

import Foundation

/// Adjustable thresholds for live pedestrian navigation. All distances are metres; times are seconds.
struct NavigationConfiguration: Equatable {
    // MARK: GPS quality
    /// Fixes with a larger reported error radius may still move progress, but they never count toward
    /// an off-route or arrival decision.
    var maximumPreferredAccuracy = 20.0
    /// Fixes worse than this are too vague even to move progress along the route.
    var maximumUsableAccuracy = 50.0
    /// Fixes older than this (for example a cached fix delivered after a pause) are ignored.
    var maximumLocationAge = 10.0

    // MARK: Off-route detection and rerouting
    /// Distance from the relevant part of the route that counts toward "off route".
    var offRouteDistance = 25.0
    /// Distance that counts toward "back on route". Lower than `offRouteDistance` (hysteresis) so a
    /// reading that hovers around one threshold cannot flip the state back and forth.
    var backOnRouteDistance = 15.0
    /// Precise readings in a row that must agree before the state changes.
    var offRouteConsecutiveReadings = 3
    /// Minimum time between two automatic reroute requests.
    var rerouteCooldown = 15.0

    // MARK: Route progress (map matching)
    /// The search window behind and ahead of the current progress estimate. Searching only nearby
    /// route segments stops a fix from snapping to a parallel or crossing part of the same route.
    var matchBehindDistance = 20.0
    var matchAheadDistance = 40.0
    /// Used to widen the window ahead after a gap between fixes (brisk walking pace, m/s).
    var maximumWalkingSpeed = 3.0
    /// A backward move smaller than this is treated as GPS jitter and does not reduce progress.
    var progressJitterDistance = 8.0
    /// A maneuver counts as completed once progress is this far past it.
    var maneuverCompletionDistance = 5.0
    /// Pace used for remaining-time estimates when the route provider gives no travel time (m/s).
    var defaultWalkingSpeed = 1.3

    // MARK: Arrival
    /// Distance from the destination (or the end of the walking route) that counts as arrived.
    var arrivalDistance = 12.0
    /// Arrival also requires this little of the route to remain, so passing near the destination
    /// early in a winding route cannot end navigation.
    var arrivalMaximumRemainingRoute = 30.0
    var arrivalConsecutiveReadings = 3

    // MARK: Spoken instructions
    /// "In 30 meters, turn left" is spoken when the maneuver is about this far ahead.
    var prepareAnnouncementDistance = 30.0
    /// "Turn left" is spoken when the maneuver is this close.
    var immediateAnnouncementDistance = 10.0
    /// After a maneuver, "Continue for N meters" is spoken only when the next one is at least this far.
    var continueAnnouncementMinimumDistance = 80.0
    /// The same sentence is not spoken twice within this many seconds unless the user asks to repeat.
    var duplicateSpeechInterval = 5.0

    /// The values used by the app.
    static let standard = NavigationConfiguration()
}
