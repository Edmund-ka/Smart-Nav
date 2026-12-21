// LiveNavigationChecks.swift
//
// Automated checks for the MapKit-based live navigation core (Argus/Navigation). They run inside the
// same command-line check program as the other model checks (see scripts/check_models.py), so they
// use no network, GPS, speech or simulator. Routes are built from simple shapes measured in metres
// near Tennessee State University, and walkers are simulated by generating `LocationSample` values
// along, beside, or away from those shapes. Every check uses `precondition`, so any failure stops the
// program with the message shown.

import Foundation

enum LiveNavigationChecks {
    static func run() {
        checkSimulatedWalk()
        checkDistanceAndProjection()
        checkManeuverPlacementAndKinds()
        checkProgressAndStepAdvancement()
        checkParallelPathMatching()
        checkOffRouteAndCooldown()
        checkAccuracyFiltering()
        checkArrival()
        checkAnnouncementsAreNotRepeated()
        checkSpeechRepeatFilter()
        checkStateTransitions()
        checkRerouteResetsRouteState()
        checkSpokenDistances()
        print(
            "PASS: live navigation distance, projection, progress, step advance, parallel paths, off-route, accuracy filter, cooldown, arrival, speech de-duplication, state transitions and reroute reset"
        )
    }

    static func checkSimulatedWalk() {
        let route = lRoute()
        let end = route.coordinates.last!
        let destination = destination(at: end)
        let unmarked = NavigationRoute(coordinates: route.coordinates, expectedTravelTime: 0, steps: [])
        var bend = SimulatedWalk(route: unmarked, destination: destination)
        precondition(abs((bend.nextTurn ?? 0) - 200) < 1)
        bend.inject(.miss)
        for _ in 0..<200 { _ = bend.advance() }
        precondition(bend.engine.isRerouteInFlight)
        let shortRoute = NavigationRoute(
            coordinates: [origin, point(east: 80, north: 0)], expectedTravelTime: 0, steps: [])
        var gap = SimulatedWalk(route: shortRoute, destination: destination)
        for _ in 0..<80 { _ = gap.advance() }
        precondition(gap.engine.hasArrived && gap.instruction.contains("selected pin"))
        for fault in [nil, .drift, .outage] as [SimulatedWalk.Incident?] {
            var walk = SimulatedWalk(route: route, destination: destination)
            _ = walk.start()
            for _ in 0..<20 { _ = walk.advance() }
            let before = walk.engine.progress.distanceTraveled
            if let fault { walk.inject(fault) }
            for _ in 0..<15 { _ = walk.advance() }
            if fault != nil {
                precondition(walk.engine.progress.distanceTraveled == before)
                if fault == .outage { precondition(walk.fix == nil) }
                if fault == .drift {
                    precondition(walk.engine.lastReadingQuality == .imprecise)
                    precondition(walk.fix!.coordinate.distance(to: walk.position) > 35)
                }
            }
            _ = walk.advance()
            precondition(walk.incident == nil && walk.engine.progress.distanceTraveled > before)
            for _ in 0..<300 { _ = walk.advance() }
            precondition(walk.engine.hasArrived && walk.reroutes == 0)
        }
        for fault in [SimulatedWalk.Incident.miss, .depart] {
            var walk = SimulatedWalk(route: route, destination: destination)
            walk.inject(fault)
            var requests = 0
            for _ in 0..<240 {
                if walk.advance().contains(.requestReroute) { requests += 1 }
            }
            precondition(requests == 1 && walk.engine.isOffRoute)
            if fault == .miss { precondition(walk.position.longitude > route.coordinates[2].longitude) }
            let replacement = NavigationRoute(coordinates: [walk.position, end], expectedTravelTime: 0, steps: [])
            _ = walk.replaceRoute(replacement)
            precondition(walk.nextTurn == nil)
            walk.inject(.miss)
            precondition(walk.incident == nil)
            for _ in 0..<400 { _ = walk.advance() }
            precondition(walk.reroutes == 1 && walk.engine.hasArrived)
        }
        print("PASS: simulated walk, GPS loss and drift recovery, missed turn, forced departure, reroute and arrival")
    }

    // MARK: Helpers

    /// TSU's default map centre, used as the origin of every test shape.
    static let origin = MapCoordinate(latitude: 36.1676, longitude: -86.8303)
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A coordinate `east` and `north` metres from the origin (flat approximation, fine at this scale).
    static func point(east: Double, north: Double) -> MapCoordinate {
        let metresPerDegree = 6_371_000 * Double.pi / 180
        return MapCoordinate(
            latitude: origin.latitude + north / metresPerDegree,
            longitude: origin.longitude + east / (metresPerDegree * cos(origin.latitude * .pi / 180)))
    }

    static func sample(_ coordinate: MapCoordinate, accuracy: Double = 5, at seconds: Double) -> LocationSample {
        LocationSample(
            coordinate: coordinate, horizontalAccuracy: accuracy, timestamp: start.addingTimeInterval(seconds))
    }

    /// 200 m east, then a left turn and 150 m north. Steps mimic MapKit: an empty departure step,
    /// the turn, and the arrival step.
    static func lRoute() -> NavigationRoute {
        let a = point(east: 0, north: 0)
        let corner = point(east: 200, north: 0)
        let end = point(east: 200, north: 150)
        return NavigationRoute(
            coordinates: [a, point(east: 100, north: 0), corner, end], expectedTravelTime: 350 / 1.4,
            steps: [
                .init(instruction: "", distance: 200, startCoordinate: a),
                .init(instruction: "Turn left onto North Street", distance: 150, startCoordinate: corner),
                .init(instruction: "Arrive at the destination", distance: 0, startCoordinate: end),
            ])
    }

    /// A U shape: 200 m east, `gap` m north, 200 m west. The two long legs run parallel `gap` m apart.
    static func uRoute(gap: Double) -> NavigationRoute {
        let a = point(east: 0, north: 0)
        let b = point(east: 200, north: 0)
        let c = point(east: 200, north: gap)
        let d = point(east: 0, north: gap)
        return NavigationRoute(
            coordinates: [a, b, c, d], expectedTravelTime: 0,
            steps: [
                .init(instruction: "", distance: 200, startCoordinate: a),
                .init(instruction: "Turn left", distance: gap, startCoordinate: b),
                .init(instruction: "Turn left", distance: 200, startCoordinate: c),
                .init(instruction: "Arrive at the destination", distance: 0, startCoordinate: d),
            ])
    }

    static func destination(at coordinate: MapCoordinate) -> NavigationDestination {
        NavigationDestination(id: "test", name: "Test Hall", subtitle: nil, coordinate: coordinate, source: .search)
    }

    static func near(_ value: Double, _ expected: Double, _ tolerance: Double = 0.5) -> Bool {
        abs(value - expected) <= tolerance
    }

    // MARK: Checks

    static func checkDistanceAndProjection() {
        // 0.001° of latitude is about 111.2 m everywhere.
        let north = MapCoordinate(latitude: origin.latitude + 0.001, longitude: origin.longitude)
        precondition(near(origin.distance(to: north), 111.19, 0.1), "Haversine distance must match 0.001° latitude")
        // A point 10 m north of the middle of a 200 m east-west segment projects onto its middle.
        let line = [point(east: 0, north: 0), point(east: 200, north: 0)]
        guard let projection = MapGeometry.project(point(east: 100, north: 10), onto: line) else {
            preconditionFailure("Projection must exist for a valid line")
        }
        precondition(near(projection.distance, 10), "Perpendicular distance should be 10 m")
        precondition(near(projection.progress, 100), "Projected progress should be the segment midpoint")
        // Beyond the end of the segment, the projection clamps to the endpoint.
        let beyond = MapGeometry.project(point(east: 230, north: 0), onto: line)
        precondition(beyond.map { near($0.progress, 200) && near($0.distance, 30) } == true, "Projection must clamp")
    }

    static func checkManeuverPlacementAndKinds() {
        let route = lRoute()
        precondition(near(route.distance, 350, 1), "Route length is the polyline length")
        precondition(near(route.steps[1].maneuverDistance, 200, 1), "Turn is placed at the corner")
        precondition(near(route.steps[2].maneuverDistance, 350, 1), "Arrival is placed at the end")
        // Real MapKit data: the destination step's polyline starts at the last leg, not at the end.
        let lastLeg = NavigationRoute(
            coordinates: lRoute().coordinates, expectedTravelTime: 0,
            steps: [
                .init(instruction: "Proceed to the route", distance: 0, startCoordinate: point(east: 0, north: 0)),
                .init(instruction: "Turn left", distance: 50, startCoordinate: point(east: 200, north: 0)),
                .init(
                    instruction: "The destination is on your right", distance: 100,
                    startCoordinate: point(east: 200, north: 50)),
            ])
        precondition(near(lastLeg.steps[2].maneuverDistance, 350, 1), "Destination step belongs at the route end")
        precondition(ManeuverKind(instruction: "Proceed to the route") == .straight)
        precondition(near(route.walkingSpeed(default: 1.3), 1.4, 0.01), "Pace comes from the provider estimate")
        precondition(ManeuverKind(instruction: "Turn left onto North Street") == .turnLeft)
        precondition(ManeuverKind(instruction: "Turn right") == .turnRight)
        precondition(ManeuverKind(instruction: "Slight left onto the path") == .slightLeft)
        precondition(ManeuverKind(instruction: "Arrive at the destination") == .arrive)
        precondition(ManeuverKind(instruction: "") == .depart)
        precondition(ManeuverKind(instruction: "Continue onto Main Street") == .straight)
    }

    static func checkProgressAndStepAdvancement() {
        var tracker = RouteProgressTracker(route: lRoute())
        precondition(tracker.initialProgress.upcomingStepIndex == 1, "The departure step is never the next maneuver")
        // Walk 1.4 m per second along the route. Remember where the upcoming step changes.
        var advancedAt: Double?
        var lastProgress = 0.0
        for second in 0...250 {
            let along = Double(second) * 1.4
            let position = along <= 200 ? point(east: along, north: 0) : point(east: 200, north: along - 200)
            let progress = tracker.update(with: sample(position, at: Double(second)))
            precondition(progress.distanceTraveled + 0.01 >= lastProgress, "Progress must not decrease on a clean walk")
            lastProgress = progress.distanceTraveled
            if advancedAt == nil, progress.upcomingStepIndex == 2 { advancedAt = along }
            if along < 200 {
                precondition(progress.upcomingStepIndex == 1, "Before the corner the next maneuver is the turn")
                precondition(near(progress.distanceToManeuver, 200 - along, 1), "Distance to the turn counts down")
            }
            precondition(near(progress.distanceRemaining, max(0, 350 - min(along, 350)), 1.5), "Remaining distance")
        }
        // The turn is completed a few metres after the corner (maneuverCompletionDistance = 5 m).
        precondition(advancedAt.map { $0 >= 204 && $0 <= 207 } == true, "Step advances just after the corner")
        // Remaining time uses the provider's pace: 350 m at 1.4 m/s is 250 s.
        precondition(near(RouteProgressTracker(route: lRoute()).initialProgress.timeRemaining, 250, 1))
        // Small backward GPS jitter does not move progress backwards.
        var jitter = RouteProgressTracker(route: lRoute())
        _ = jitter.update(with: sample(point(east: 50, north: 0), at: 0))
        let wobble = jitter.update(with: sample(point(east: 46, north: 2), at: 1))
        precondition(near(wobble.distanceTraveled, 50), "A 4 m backward wobble is ignored")
    }

    static func checkParallelPathMatching() {
        // Legs 30 m apart. A fix 18 m north of the first leg is closer to the return leg (12 m), so a
        // whole-route search would jump hundreds of metres ahead. The windowed search must not.
        let route = uRoute(gap: 30)
        var tracker = RouteProgressTracker(route: route)
        _ = tracker.update(with: sample(point(east: 20, north: 0), at: 0))
        let drifted = tracker.update(with: sample(point(east: 22, north: 18), at: 1))
        precondition(drifted.distanceTraveled < 40, "Drift toward a parallel leg must not jump progress")
        let unrestricted = MapGeometry.project(point(east: 22, north: 18), onto: route.coordinates)
        precondition((unrestricted?.progress ?? 0) > 300, "Sanity check: the unwindowed match is the wrong leg")
    }

    static func checkOffRouteAndCooldown() {
        let route = lRoute()
        var engine = RouteGuidanceEngine(route: route, destination: destination(at: point(east: 200, north: 150)))
        _ = engine.startAnnouncement()
        // Walk 60 m along the route, then step 40 m south of it and stay there.
        for second in 0..<40 {
            _ = engine.process(
                sample(point(east: Double(second) * 1.5, north: 0), at: Double(second)),
                now: start.addingTimeInterval(Double(second)))
        }
        var requests: [Double] = []
        for second in 40..<80 {
            let time = Double(second)
            let outputs = engine.process(
                sample(point(east: 60, north: -40), at: time), now: start.addingTimeInterval(time))
            if outputs.contains(.requestReroute) {
                requests.append(time)
                // Simulate a reroute that fails immediately (for example, no network).
                engine.rerouteFailed()
            }
        }
        precondition(requests.first == 42, "Three consecutive off-route readings trigger the first reroute")
        precondition(requests == [42, 57, 72], "Later automatic reroutes respect the 15 s cooldown: \(requests)")

        // While a request is running, no second request is made even after the cooldown.
        var busy = RouteGuidanceEngine(route: route, destination: destination(at: point(east: 200, north: 150)))
        var busyRequests = 0
        for second in 0..<60 {
            let outputs = busy.process(
                sample(point(east: 60, north: -40), at: Double(second)), now: start.addingTimeInterval(Double(second)))
            if outputs.contains(.requestReroute) { busyRequests += 1 }
        }
        precondition(busyRequests == 1 && busy.isRerouteInFlight, "Only one reroute may be in flight")
    }

    static func checkAccuracyFiltering() {
        let route = lRoute()
        // Readings 40 m away but with 35 m reported accuracy never count toward off-route.
        var vague = RouteGuidanceEngine(route: route, destination: destination(at: point(east: 200, north: 150)))
        for second in 0..<30 {
            let outputs = vague.process(
                sample(point(east: 20, north: -40), accuracy: 35, at: Double(second)),
                now: start.addingTimeInterval(Double(second)))
            precondition(!outputs.contains(.requestReroute), "Imprecise readings must not trigger rerouting")
        }
        precondition(vague.lastReadingQuality == .imprecise)
        // Isolated precise outliers between good readings break the streak instead of building it.
        var noisy = RouteGuidanceEngine(route: route, destination: destination(at: point(east: 200, north: 150)))
        for second in 0..<60 {
            let outlier = second % 3 == 2
            let position = outlier ? point(east: Double(second), north: 45) : point(east: Double(second), north: 2)
            let outputs = noisy.process(
                sample(position, at: Double(second)), now: start.addingTimeInterval(Double(second)))
            precondition(!outputs.contains(.requestReroute), "Single outliers must not trigger rerouting")
        }
        // Stale and invalid readings are rejected and change nothing.
        var stale = RouteGuidanceEngine(route: route, destination: destination(at: point(east: 200, north: 150)))
        _ = stale.process(sample(point(east: 80, north: 0), at: 0), now: start.addingTimeInterval(30))
        precondition(stale.lastReadingQuality == .rejected && stale.progress.distanceTraveled == 0, "Stale fix ignored")
        _ = stale.process(sample(point(east: 80, north: 0), accuracy: -1, at: 31), now: start.addingTimeInterval(31))
        precondition(stale.lastReadingQuality == .rejected, "Negative accuracy is invalid")
    }

    static func checkArrival() {
        // U route with legs 10 m apart: the destination is 10 m from the start, but 410 m away by route.
        let route = uRoute(gap: 10)
        let end = point(east: 0, north: 10)
        var engine = RouteGuidanceEngine(route: route, destination: destination(at: end))
        for second in 0..<5 {
            let outputs = engine.process(
                sample(point(east: 0, north: 0), at: Double(second)), now: start.addingTimeInterval(Double(second)))
            precondition(!outputs.contains(.arrived), "Passing near the destination early must not count as arrival")
        }
        // Walk the whole route at 1.5 m/s and record where arrival is confirmed.
        var arrivedAt: Double?
        var time = 5.0
        var along = 0.0
        while along <= 440 {
            let position =
                along <= 200
                ? point(east: along, north: 0)
                : along <= 210 ? point(east: 200, north: along - 200) : point(east: max(0, 410 - along), north: 10)
            let outputs = engine.process(sample(position, at: time), now: start.addingTimeInterval(time))
            if outputs.contains(.arrived) {
                arrivedAt = along
                break
            }
            along += 1.5
            time += 1
        }
        // Within 12 m of the end and confirmed by three readings, 1.5 m apart.
        precondition(
            arrivedAt.map { $0 >= 398 && $0 <= 412 } == true,
            "Arrival near the route end: \(String(describing: arrivedAt))")
        precondition(
            engine.hasArrived
                && engine.process(sample(end, at: time + 1), now: start.addingTimeInterval(time + 1)).isEmpty)

        // At the destination but with poor accuracy: no arrival.
        var detector = ArrivalDetector()
        for _ in 0..<5 {
            precondition(!detector.update(distanceToDestination: 3, distanceRemaining: 3, horizontalAccuracy: 30))
        }
        // Two good readings then one far reading resets the streak.
        precondition(!detector.update(distanceToDestination: 3, distanceRemaining: 3, horizontalAccuracy: 5))
        precondition(!detector.update(distanceToDestination: 3, distanceRemaining: 3, horizontalAccuracy: 5))
        precondition(!detector.update(distanceToDestination: 40, distanceRemaining: 3, horizontalAccuracy: 5))
        precondition(detector.consecutiveReadings == 0, "A far reading resets the arrival streak")
    }

    static func checkAnnouncementsAreNotRepeated() {
        let route = lRoute()
        var engine = RouteGuidanceEngine(route: route, destination: destination(at: point(east: 200, north: 150)))
        var spoken = [engine.startAnnouncement()]
        // Walk at 1 m per reading, plus a few repeated readings at the same place (standing still).
        var time = 0.0
        for along in stride(from: 0.0, through: 360, by: 1) {
            let position = along <= 200 ? point(east: along, north: 0) : point(east: 200, north: min(150, along - 200))
            for _ in 0..<(Int(along) % 50 == 0 ? 3 : 1) {
                for output in engine.process(sample(position, at: time), now: start.addingTimeInterval(time)) {
                    if case .speak(let text) = output { spoken.append(text) }
                }
                time += 1
            }
        }
        precondition(spoken.first == "Starting navigation to Test Hall. In 200 meters, turn left onto North Street.")
        precondition(spoken.filter { $0 == "In 30 meters, turn left onto North Street." }.count == 1, "\(spoken)")
        precondition(spoken.filter { $0 == "Turn left onto North Street." }.count == 1, "\(spoken)")
        precondition(spoken.filter { $0.hasPrefix("Continue for") }.count == 1, "\(spoken)")
        precondition(spoken.filter { $0.hasPrefix("Your destination is about") }.count == 1, "\(spoken)")
        precondition(spoken.last == "You have arrived at Test Hall.", "\(spoken)")
        precondition(Set(spoken).count == spoken.count, "No sentence may be spoken twice: \(spoken)")
        precondition(!spoken.contains { $0.contains("Arrive at the destination") }, "Arrival waits for confirmation")
    }

    static func checkSpeechRepeatFilter() {
        var filter = SpeechRepeatFilter(interval: 5)
        precondition(filter.shouldSpeak("Turn left.", at: start))
        precondition(!filter.shouldSpeak("Turn left.", at: start.addingTimeInterval(2)), "Duplicate within 5 s")
        precondition(filter.shouldSpeak("Turn right.", at: start.addingTimeInterval(3)), "Different text is spoken")
        precondition(filter.shouldSpeak("Turn left.", at: start.addingTimeInterval(4)), "Not a duplicate of the last")
        precondition(filter.shouldSpeak("Turn left.", at: start.addingTimeInterval(9.5)), "Allowed after the interval")
    }

    static func checkStateTransitions() {
        var state = NavigationState.idle
        for (action, expected) in [
            (NavigationState.Action.beginSearch, NavigationState.searching),
            (.requestRoute, .calculatingRoute),
            (.routeReady, .routePreview),
            (.startNavigation, .navigating),
            (.beginReroute, .rerouting),
            (.rerouteFinished, .navigating),
            (.arrive, .arrived),
            (.end, .idle),
        ] {
            state = state.applying(action)
            precondition(state == expected, "Expected \(expected) after \(action), got \(state)")
        }
        // Invalid or late actions leave the state unchanged.
        precondition(NavigationState.idle.applying(.routeReady) == .idle, "A late route result after cancel is ignored")
        precondition(NavigationState.idle.applying(.startNavigation) == .idle, "Cannot navigate without a preview")
        precondition(NavigationState.routePreview.applying(.arrive) == .routePreview)
        precondition(NavigationState.arrived.applying(.beginReroute) == .arrived)
        precondition(NavigationState.calculatingRoute.applying(.routeFailed("No route")) == .failed("No route"))
        precondition(NavigationState.failed("x").applying(.requestRoute) == .calculatingRoute, "Retry after failure")
        precondition(NavigationState.navigating.applying(.end) == .idle && NavigationState.rerouting.isGuiding)
    }

    static func checkRerouteResetsRouteState() {
        var engine = RouteGuidanceEngine(route: lRoute(), destination: destination(at: point(east: 200, north: 150)))
        _ = engine.startAnnouncement()
        for second in 0..<50 {
            _ = engine.process(
                sample(point(east: Double(second) * 2, north: 0), at: Double(second)),
                now: start.addingTimeInterval(Double(second)))
        }
        precondition(engine.progress.distanceTraveled > 90)
        engine.beginRerouteRequest(at: start.addingTimeInterval(50))
        let replacement = NavigationRoute(
            coordinates: [point(east: 98, north: 0), point(east: 200, north: 0), point(east: 200, north: 150)],
            expectedTravelTime: 0,
            steps: [
                .init(instruction: "", distance: 102, startCoordinate: point(east: 98, north: 0)),
                .init(instruction: "Turn left", distance: 150, startCoordinate: point(east: 200, north: 0)),
                .init(
                    instruction: "Arrive at the destination", distance: 0, startCoordinate: point(east: 200, north: 150)
                ),
            ])
        engine.applyReroute(replacement)
        precondition(engine.route == replacement, "The new route replaces the old one")
        precondition(engine.progress.distanceTraveled == 0, "Progress restarts on the new route")
        precondition(!engine.isRerouteInFlight && !engine.isOffRoute, "Reroute flags are cleared")
        precondition(near(engine.progress.distanceRemaining, 252, 1), "Remaining distance comes from the new route")
        precondition(engine.rerouteAnnouncement() == "Route updated. In 100 meters, turn left.", "Reroute speech")
    }

    static func checkSpokenDistances() {
        precondition(InstructionAnnouncer.spokenDistance(2) == "5 meters")
        precondition(InstructionAnnouncer.spokenDistance(28) == "30 meters")
        precondition(InstructionAnnouncer.spokenDistance(142) == "140 meters")
        precondition(InstructionAnnouncer.spokenDistance(1260) == "1.3 kilometers")
        precondition(InstructionAnnouncer.lowercasingFirstLetter("Turn left onto Main St.") == "turn left onto Main St")
    }
}
