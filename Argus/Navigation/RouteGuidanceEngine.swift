// RouteGuidanceEngine.swift
//
// The decision-making core of live navigation. For every location reading it runs the same pipeline,
// whether the reading came from the iPhone's GPS, a simulated walk, or a test:
//
//   1. Reject unusable readings: invalid coordinates, negative accuracy, or stale timestamps.
//   2. Update route progress (`RouteProgressTracker`): distance traveled, next maneuver, remaining
//      distance and time.
//   3. Off-route check (`OffRouteDetector`, reused from the campus engine): only precise readings
//      (accuracy ≤ 20 m) count, three in a row beyond 25 m are needed to leave the route, and a
//      lower 15 m threshold is used to come back (hysteresis). An imprecise reading breaks the streak,
//      so bad GPS makes rerouting less likely, not more.
//   4. Rerouting request: when off route, ask for a new route at most once per cooldown period
//      (15 s) and never while a request is already running.
//   5. Arrival (`ArrivalDetector`): several precise readings close to the destination with little of
//      the route left.
//   6. Spoken instructions (`InstructionAnnouncer`): each sentence once per maneuver.
//
// The engine never touches hardware, the network, or the clock: callers pass the time in. It returns
// a list of `Output` values and `NavigationManager` acts on them (speaks, requests a route, ends the
// journey). That separation is what lets live, simulated and tested walks share identical behavior.

import Foundation

struct RouteGuidanceEngine {
    enum Output: Equatable {
        case speak(String)
        case requestReroute
        case offRoute
        case backOnRoute
        case arrived
    }

    /// How the latest reading was used, for the signal indicator on screen.
    enum ReadingQuality: Equatable { case none, good, imprecise, rejected }

    let destination: NavigationDestination
    let configuration: NavigationConfiguration
    private(set) var route: NavigationRoute
    private(set) var progress: RouteProgress
    private(set) var isOffRoute = false
    private(set) var hasArrived = false
    private(set) var isRerouteInFlight = false
    private(set) var lastRerouteRequest: Date?
    private(set) var lastReadingQuality: ReadingQuality = .none

    private var tracker: RouteProgressTracker
    private var offRouteDetector: OffRouteDetector
    private var arrivalDetector: ArrivalDetector
    private var announcer: InstructionAnnouncer

    init(route: NavigationRoute, destination: NavigationDestination, configuration: NavigationConfiguration = .standard)
    {
        self.route = route
        self.destination = destination
        self.configuration = configuration
        tracker = RouteProgressTracker(route: route, configuration: configuration)
        progress = tracker.initialProgress
        offRouteDetector = Self.makeOffRouteDetector(configuration)
        arrivalDetector = ArrivalDetector(configuration: configuration)
        announcer = InstructionAnnouncer(configuration: configuration)
    }

    /// The first spoken sentence. Also marks the first instruction as already announced.
    mutating func startAnnouncement() -> String {
        announcer.startAnnouncement(destinationName: destination.name, progress: progress, route: route)
    }

    /// The current instruction for the Repeat button.
    var currentInstruction: String {
        if hasArrived { return "You have arrived at \(destination.name)." }
        if isOffRoute { return "You are off the route. Head back toward the highlighted path." }
        return InstructionAnnouncer.currentInstruction(
            progress: progress, route: route, destinationName: destination.name, configuration: configuration)
    }

    /// Processes one reading. `now` is the evaluation time (the sample's own time in tests and replay).
    mutating func process(_ sample: LocationSample, now: Date) -> [Output] {
        guard !hasArrived else { return [] }

        // 1. Unusable readings change nothing.
        guard sample.coordinate.isValid, sample.horizontalAccuracy >= 0, sample.horizontalAccuracy.isFinite,
            now.timeIntervalSince(sample.timestamp) <= configuration.maximumLocationAge
        else {
            lastReadingQuality = .rejected
            return []
        }
        let precise = sample.horizontalAccuracy <= configuration.maximumPreferredAccuracy
        lastReadingQuality = precise ? .good : .imprecise

        // 2. Progress along the route.
        progress = tracker.update(with: sample)
        var outputs: [Output] = []

        // 3. Off-route detection with precise readings only.
        if precise, let distance = progress.distanceFromRoute {
            if offRouteDetector.update(distance: distance) != nil {
                isOffRoute = offRouteDetector.offRoute
                outputs.append(isOffRoute ? .offRoute : .backOnRoute)
                if !isOffRoute { outputs.append(.speak("Back on route.")) }
            }
        } else {
            offRouteDetector.resetConfirmation()
        }

        // 4. While off route, ask for a new route (rate limited). Arrival and turns wait until then.
        if isOffRoute {
            arrivalDetector.reset()
            if canRequestReroute(at: now) {
                beginRerouteRequest(at: now)
                outputs.append(.requestReroute)
                outputs.append(.speak("Recalculating route."))
            } else if outputs.contains(.offRoute) {
                outputs.append(.speak("You are off the route."))
            }
            return outputs
        }

        // 5. Arrival, using straight-line distance AND route progress over several readings.
        let destinationDistance = min(
            sample.coordinate.distance(to: destination.coordinate),
            route.coordinates.last.map { sample.coordinate.distance(to: $0) } ?? .infinity)
        if arrivalDetector.update(
            distanceToDestination: destinationDistance, distanceRemaining: progress.distanceRemaining,
            horizontalAccuracy: sample.horizontalAccuracy)
        {
            hasArrived = true
            outputs.append(.arrived)
            outputs.append(.speak("You have arrived at \(destination.name)."))
            return outputs
        }

        // 6. Turn-by-turn speech.
        if let sentence = announcer.announcement(for: progress, route: route) {
            outputs.append(.speak(sentence))
        }
        return outputs
    }

    /// True when an automatic reroute may be requested now.
    func canRequestReroute(at now: Date) -> Bool {
        guard !isRerouteInFlight else { return false }
        guard let lastRerouteRequest else { return true }
        return now.timeIntervalSince(lastRerouteRequest) >= configuration.rerouteCooldown
    }

    /// Marks a reroute request as started. Used for automatic requests and the manual "Try again".
    mutating func beginRerouteRequest(at now: Date) {
        isRerouteInFlight = true
        lastRerouteRequest = now
    }

    /// Replaces the route after a successful reroute and resets all route-specific state.
    mutating func applyReroute(_ newRoute: NavigationRoute) {
        route = newRoute
        tracker = RouteProgressTracker(route: newRoute, configuration: configuration)
        progress = tracker.initialProgress
        offRouteDetector = Self.makeOffRouteDetector(configuration)
        arrivalDetector.reset()
        announcer = InstructionAnnouncer(configuration: configuration)
        isOffRoute = false
        isRerouteInFlight = false
    }

    /// A reroute failed. Guidance continues on the old route; the cooldown still applies before the
    /// next automatic attempt.
    mutating func rerouteFailed() {
        isRerouteInFlight = false
    }

    /// Announcement after a successful reroute, e.g. "Route updated. In 40 meters, turn right."
    mutating func rerouteAnnouncement() -> String {
        // Mark the first instruction as spoken so it is not immediately repeated.
        _ = announcer.announcement(for: progress, route: route)
        return "Route updated. " + currentInstruction
    }

    private static func makeOffRouteDetector(_ configuration: NavigationConfiguration) -> OffRouteDetector {
        var detector = OffRouteDetector()
        detector.departureMeters = configuration.offRouteDistance
        detector.returnMeters = configuration.backOnRouteDistance
        detector.confirmationCount = configuration.offRouteConsecutiveReadings
        return detector
    }
}
