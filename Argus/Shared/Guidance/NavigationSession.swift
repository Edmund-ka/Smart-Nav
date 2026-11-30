// NavigationSession.swift
//
// This file is the heart of Argus: the navigation engine that follows a walker along a planned route.
// It is written as a state machine, meaning it is always in one status (waiting, following, uncertain,
// off route, arrived, or stopped) and each new location reading may move it to a different status.
// For every reading, `receive` runs a pipeline of checks. First it rejects readings that cannot be
// trusted: invalid numbers, timestamps that go backwards or into the future, poor accuracy, stale
// data, or a jump too far to have been walked. Then it "map matches" the reading, snapping it onto the
// nearest point of the route inside a window around where the walker was last estimated to be. It
// uses an off-route detector with hysteresis to decide if the walker has left or rejoined the route,
// smooths progress along the route with an alpha-beta filter, announces upcoming turns, crossings,
// stairs, and (in simulations) staged obstacles, and confirms arrival only after several readings near
// the destination. If the walker is confirmed off route, it tries to reroute from a verified junction.
// The session never touches hardware, speaks, or reads the clock itself; callers pass in readings and
// the current time. That design lets the exact same code run for live GPS, simulations, recorded
// replays, and automated tests, and produce the same results each time.

import Foundation

/// The common state machine for live GPS, synthetic positions, and recorded GPS.
/// It never starts hardware, speaks, or reads wall-clock time; callers supply the evaluation clock.
struct NavigationSession {
    enum Status: String { case waiting, following, uncertain, offRoute, arrived, stopped }
    private(set) var route: PlannedRoute  // `var` because rerouting can replace it.
    let graph: CampusGraph
    let preferences: RoutePreferences
    let source: PositionSource
    var settings: NavigationSettings
    private(set) var status: Status = .waiting
    private(set) var progress = 0.0  // Estimated metres walked along the route.
    private(set) var position: NavigationPosition?  // The last accepted raw reading.
    private(set) var matchedPosition: MapCoordinate?  // That reading snapped onto the route line.
    private(set) var events: [NavigationEvent] = []  // Every event produced so far, in order.
    // Read-only audit label for the last fix; does not alter thresholds or guidance decisions.
    private(set) var lastInputDecision = "notReceived"
    private(set) var rejectedReadings = 0
    private(set) var acceptedReadings = 0
    private(set) var recentPositions: [NavigationPosition] = []  // The last 8 accepted readings (for the map trail).
    /// Smoothed walking speed along the route (m/s); lets the screen glide between GPS fixes.
    private(set) var speed = 0.0
    /// Sensor time of the last progress estimate.
    private(set) var lastProgressTime: Date?
    private var detector = OffRouteDetector()
    private(set) var instructions: [RouteInstruction]  // Pre-computed turns and warnings for this route.
    /// Staged obstacles for simulated walks; always empty for live GPS and recorded replay.
    private(set) var obstacles: [RouteObstacle] = []
    private var emitted = Set<String>()  // IDs of instructions/obstacles already announced (never repeat).
    private var lastInputTime: Date?  // Timestamp of the most recent reading, accepted or not.
    private var lastAccepted: NavigationPosition?  // Most recent reading that passed the checks.
    private var lastConfirmation: Date?  // When the off-route detector last counted a reading.
    private var arrivalStart: Date?  // When the current run of "near the destination" readings began.
    private var arrivalCount = 0
    private var startedNearOrigin = false  // Guidance only begins after the walker is seen near the start.
    private var lastRerouteAttempt: Date?

    // Convenience values used by the screens.
    var lastInstruction: String { events.last?.message ?? "Waiting for a reliable position." }
    // The first instruction that is still ahead of the walker.
    var nextInstruction: RouteInstruction? { instructions.first { $0.meters >= progress } }
    // `map` on an optional: if there is a next instruction, compute the metres to it; otherwise nil.
    var distanceToNext: Double? { nextInstruction.map { max(0, $0.meters - progress) } }
    var remaining: Double { max(0, route.distance - progress) }

    init(
        graph: CampusGraph, route: PlannedRoute, source: PositionSource,
        preferences: RoutePreferences = RoutePreferences(), settings: NavigationSettings = NavigationSettings(),
        started: Date
    ) throws {
        // Safety gate: live GPS guidance is refused unless the route is verified or walk-reviewed.
        guard source != .live || graph.permitsLiveGuidance(for: route) else {
            throw GraphLoadError.invalid(
                "Live guidance requires a verified route or an explicitly reviewed walked route.")
        }
        self.graph = graph
        self.route = route
        self.source = source
        self.preferences = preferences
        self.settings = settings
        // Copy the hysteresis thresholds into the off-route detector.
        detector.departureMeters = settings.departureMeters
        detector.returnMeters = settings.rejoinMeters
        instructions = RouteInstructions.make(for: route)
        if source == .simulation { obstacles = RouteObstacle.placed(on: route.coordinates) }
        // The first event depends on the source. For live walks starting on stairs, warn first.
        emit(
            .started, at: started,
            message: source == .live
                ? (route.steps.first?.edge.stairs == .yes
                    ? "Stairs ahead at Boyd Hall. Descend to the sidewalk when ready. Argus navigation started."
                    : "Argus navigation started. Confirm your position at the route start.")
                : source == .simulation
                    ? "Navigation started."
                    : "Recorded replay started. Map data may be unverified.")
    }

    /// Passing sensor time as `now` makes replay speed irrelevant to decision timing.
    // Processes one reading and returns only the events created by it. `mutating` is needed because a
    // struct method that changes the struct's own properties must be marked so in Swift.
    // `@discardableResult` lets callers ignore the returned array without a compiler warning.
    @discardableResult mutating func receive(_ reading: NavigationPosition, now: Date) -> [NavigationEvent] {
        let firstEvent = events.count  // Remember where new events will start.
        lastInputDecision = "terminalSession"
        // Once arrived or stopped, the session ignores all further input.
        guard status != .arrived, status != .stopped else { return [] }
        // Step 1: reject readings from the wrong source or with invalid (NaN/infinite) numbers.
        guard reading.source == source, reading.coordinate.isValid, reading.accuracy.isFinite,
            reading.time.timeIntervalSince1970.isFinite
        else {
            lastInputDecision = "invalidInput"
            rejectedReadings += 1
            markUncertain(at: now)
            return Array(events.dropFirst(firstEvent))
        }
        // Old callbacks never move session time backwards or reset an already confirmed state.
        if let lastInputTime, reading.time <= lastInputTime {
            lastInputDecision = "nonIncreasingTime"
            rejectedReadings += 1
            return []
        }
        // A future-dated corrupt fix must not poison ordering for later valid observations.
        // (More than 1 second ahead of the evaluation clock is treated as corrupt.)
        guard reading.time.timeIntervalSince(now) <= 1 else {
            lastInputDecision = "futureTimestamp"
            rejectedReadings += 1
            markUncertain(at: now)
            return Array(events.dropFirst(firstEvent))
        }
        lastInputTime = reading.time
        // Step 2: reject readings that are too inaccurate or too old.
        guard reading.accuracy >= 0, reading.accuracy <= settings.maximumAccuracy,
            now.timeIntervalSince(reading.time) <= settings.maximumAge
        else {
            lastInputDecision =
                reading.accuracy < 0 || reading.accuracy > settings.maximumAccuracy ? "poorAccuracy" : "staleTimestamp"
            rejectedReadings += 1
            degrade(at: reading.time, now: now)
            return Array(events.dropFirst(firstEvent))
        }
        // Step 3: compare with the previous accepted reading.
        if let last = lastAccepted {
            let dt = reading.time.timeIntervalSince(last.time)
            // After a long gap, earlier confirmation streaks are no longer meaningful, so reset them.
            if dt > settings.maximumGap {
                detector.resetConfirmation()
                lastConfirmation = nil
                arrivalCount = 0
                arrivalStart = nil
            }
            // Allow the reported uncertainty of both fixes, but reject physically implausible jumps.
            // Max believable distance = max speed × elapsed time + both readings' error radii.
            if reading.coordinate.distance(to: last.coordinate) > settings.maximumWalkingSpeed * dt + last.accuracy
                + reading.accuracy
            {
                lastInputDecision = "implausibleJump"
                rejectedReadings += 1
                degrade(at: reading.time, now: now)
                return Array(events.dropFirst(firstEvent))
            }
        }
        // Windowed map matching: search only the stretch of route the walker could plausibly have reached
        // since the last estimate. This removes most jumps without discarding moderately accurate fixes.
        // Step 4: build the search window [progress - 15 m, progress + 30 m + distance possible since last
        // estimate (capped at 120 m)]. Before the walker is seen at the start, the whole route is searched.
        var window: ClosedRange<Double>?
        if startedNearOrigin, let lastProgressTime {
            let elapsed = max(0, reading.time.timeIntervalSince(lastProgressTime))
            let ahead = settings.matchAheadMeters + min(settings.maximumRouteSpeed * elapsed, 120)
            window = max(0, progress - settings.matchBehindMeters)...(progress + ahead)
        }
        lastInputDecision = "noProjection"
        guard let projection = MapGeometry.project(reading.coordinate, onto: route.coordinates, within: window)
        else { return [] }
        // The reading is accepted from here on.
        lastAccepted = reading
        position = reading
        acceptedReadings += 1
        recentPositions.append(reading)
        recentPositions = Array(recentPositions.suffix(8))
        let wasUncertain = status == .uncertain
        // Confirm with time-spaced readings: three callbacks in one burst must not count as three seconds.
        // Step 5: off-route detection. With 2 s over 3 readings, readings count at most once per second.
        let interval = settings.confirmationSeconds / Double(max(1, settings.confirmationReadings - 1))
        if lastConfirmation == nil || reading.time.timeIntervalSince(lastConfirmation!) >= interval {
            lastConfirmation = reading.time
            detector.confirmationCount = settings.confirmationReadings
            // Use the GPS error in the cautious direction: when on route, assume the walker could be
            // closer to the path than measured (subtract accuracy) so noise does not trigger "off route";
            // when off route, assume they could be further away (add accuracy) before saying "back on route".
            let conservativeDistance =
                detector.offRoute
                ? projection.distance + reading.accuracy : max(0, projection.distance - reading.accuracy)
            // The detector returns a message only when the on/off-route state actually changes.
            if let message = detector.update(distance: conservativeDistance) {
                status = detector.offRoute ? .offRoute : .following
                emit(detector.offRoute ? .offRoute : .rejoined, at: reading.time, message: message)
            }
        }
        if detector.offRoute {
            lastInputDecision = "confirmedOffRoute"
            matchedPosition = nil
            tryReroute(at: reading)
            return Array(events.dropFirst(firstEvent))
        }
        // GPS near buildings is commonly 5–15 m off, so a fix inside the walking corridor is used,
        // weighted by its reported accuracy, instead of pausing guidance.
        guard projection.distance <= settings.matchCorridorMeters else {
            lastInputDecision = "uncertainRouteMatch"
            matchedPosition = nil
            arrivalCount = 0
            arrivalStart = nil
            // Guidance pauses in the gap between the corridor and confirmed departure.
            // Keep the departure streak: these can still be accurate observations of being off path.
            if status != .uncertain {
                emit(
                    .uncertain, at: reading.time,
                    message: "Your position relative to the route is uncertain. Precise guidance is paused.")
            }
            status = .uncertain
            return Array(events.dropFirst(firstEvent))
        }
        // Step 6: guidance only starts once a reading matches within 25 m of the route start.
        if projection.progress <= settings.originMeters { startedNearOrigin = true }
        guard startedNearOrigin else {
            lastInputDecision = "originNotEstablished"
            markUncertain(at: reading.time, message: "Start at the selected route origin before following guidance.")
            return Array(events.dropFirst(firstEvent))
        }
        if wasUncertain { emit(.locationRecovered, at: reading.time, message: "Location readings have recovered.") }
        lastInputDecision = "following"
        status = .following
        // Step 7: update the smoothed progress estimate and the on-route marker position.
        updateProgress(measured: projection.progress, accuracy: reading.accuracy, time: reading.time)
        matchedPosition = MapGeometry.coordinate(at: progress, on: route.coordinates)
        // Step 8: announce any instruction that is now within range (25 m ahead to 8 m behind).
        for instruction in instructions where !emitted.contains(instruction.id) {
            let distance = instruction.meters - progress
            // A slightly late instruction is still useful; a silently skipped turn is not.
            if distance >= -settings.lateAnnouncementMeters && distance <= settings.turnLeadMeters {
                emitted.insert(instruction.id)
                let isTurn = instruction.kind == .turnLeft || instruction.kind == .turnRight
                // Turns get "Now turn left." when very close, or "In about N meters, turn left." otherwise.
                let message =
                    !isTurn
                    ? instruction.message
                    : distance <= 4
                        ? "Now \(instruction.message)."
                        : "In about \(Int(distance.rounded())) meters, \(instruction.message)."
                emit(instruction.kind, at: reading.time, message: message, distance: max(0, distance))
            }
        }
        // Same idea for staged obstacles (simulation only), each with its own alert distance.
        for obstacle in obstacles where !emitted.contains(obstacle.id) {
            let distance = obstacle.meters - progress
            if distance >= -settings.lateAnnouncementMeters && distance <= obstacle.alertMeters {
                emitted.insert(obstacle.id)
                let meters = max(1, Int(distance.rounded()))
                emit(.obstacle, at: reading.time, message: obstacle.spoken(meters), distance: max(0, distance))
            }
        }
        // Arrival requires both path completion and proximity to the intended endpoint, over several fixes.
        // Step 9: near the end by progress AND by straight-line distance (allowing up to 10 m of GPS error).
        if let end = route.coordinates.last,
            remaining <= settings.arrivalRadius,
            end.distance(to: reading.coordinate) <= settings.arrivalRadius + min(reading.accuracy, 10)
        {
            if arrivalStart == nil { arrivalStart = reading.time }
            arrivalCount += 1
            // Must hold for at least 3 readings spanning at least 2 seconds.
            if arrivalCount >= settings.confirmationReadings,
                reading.time.timeIntervalSince(arrivalStart!) >= settings.confirmationSeconds
            {
                status = .arrived
                emit(
                    .arrived, at: reading.time,
                    message: source == .live
                        ? "You have reached the mapped destination."
                        : source == .simulation
                            ? "Simulated arrival at the destination." : "Replayed arrival at the destination.")
            }
        } else {
            // Any reading away from the destination breaks the arrival streak.
            arrivalStart = nil
            arrivalCount = 0
        }
        return Array(events.dropFirst(firstEvent))
    }

    /// Called by the live timer even when Core Location stops delivering fixes.
    mutating func checkFreshness(now: Date) {
        guard status != .arrived, status != .stopped else { return }
        // No good reading for longer than `maximumAge` seconds means we no longer know where the walker is.
        if lastAccepted == nil || now.timeIntervalSince(lastAccepted!.time) > settings.maximumAge {
            markUncertain(at: now)
        }
    }

    /// A rejected fix only pauses guidance once good fixes have been missing for a few seconds;
    /// one noisy reading should not interrupt the walker with an announcement.
    private mutating func degrade(at time: Date, now: Date) {
        if let lastAccepted, time.timeIntervalSince(lastAccepted.time) <= settings.uncertainGraceSeconds { return }
        markUncertain(at: min(time, now))
    }

    /// Alpha–beta filter on distance along the route. Accurate fixes move the estimate quickly;
    /// poor fixes nudge it. Speed is estimated so the estimate keeps advancing between fixes.
    // An alpha-beta filter keeps two values, position (progress) and velocity (speed). Each update it
    // (1) predicts where the walker should be now, (2) measures the error ("residual") between the
    // prediction and the new measurement, then (3) corrects position by alpha × residual and speed by
    // beta × residual / time. Here alpha and beta are scaled by how much the reading is trusted.
    private mutating func updateProgress(measured: Double, accuracy: Double, time: Date) {
        // The very first measurement is taken as-is.
        guard let last = lastProgressTime else {
            progress = measured
            speed = 0
            lastProgressTime = time
            return
        }
        let dt = max(0.05, time.timeIntervalSince(last))  // Avoid dividing by (nearly) zero.
        // Prediction, extrapolating at most 3 seconds so a long gap does not overshoot.
        let predicted = min(route.distance, progress + speed * min(dt, 3))
        let residual = measured - predicted
        // Trust is 0.5 at 8 m accuracy, close to 1 for very accurate fixes, and small for poor ones.
        let trust = 1 / (1 + pow(max(accuracy, 1) / 8, 2))
        let alpha = 0.3 + 0.6 * trust  // Between 0.3 (poor fix) and 0.9 (excellent fix).
        let beta = 0.15 * trust
        speed = min(settings.maximumRouteSpeed, max(0, speed + beta * residual / dt))
        // Walkers rarely reverse along a guided route; allow only small backward corrections per fix.
        let next = max(predicted + alpha * residual, progress - 3)
        progress = min(route.distance, max(0, next))  // Keep progress within the route's length.
        lastProgressTime = time
    }

    // Pauses precise guidance. Announces only on the change into "uncertain", not on every bad reading,
    // and clears confirmation streaks so stale evidence cannot later confirm arrival or departure.
    mutating func markUncertain(at time: Date, message: String = "Location is uncertain. Precise guidance is paused.") {
        if status != .uncertain { emit(.uncertain, at: time, message: message) }
        status = .uncertain
        matchedPosition = nil
        detector.resetConfirmation()
        lastConfirmation = nil
        arrivalStart = nil
        arrivalCount = 0
    }

    // Ends the session (only once).
    mutating func stop(at time: Date) {
        guard status != .stopped else { return }
        status = .stopped
        emit(.stopped, at: time, message: "Navigation ended.")
    }

    /// Scripted observations are kept separate from verified map warnings and never emitted in live mode.
    mutating func demonstrate(_ message: String, at time: Date) {
        guard source == .simulation else { return }
        emit(.demonstration, at: time, message: message)
    }

    // Attempts to plan a new route to the same destination from the junction the walker is standing at.
    private mutating func tryReroute(at reading: NavigationPosition) {
        // Rate-limit attempts to once every `rerouteCooldown` seconds.
        if let lastRerouteAttempt, reading.time.timeIntervalSince(lastRerouteAttempt) < settings.rerouteCooldown {
            return
        }
        lastRerouteAttempt = reading.time
        // A replacement route must use verified edges only.
        var verifiedPreferences = preferences
        verifiedPreferences.verifiedOnly = true
        // All of these must succeed: the walker is at exactly one verified junction, it is not already
        // the destination, planning works, and the new route is fully verified.
        guard let node = RoutePlanner.matchedNode(point: reading.coordinate, accuracy: reading.accuracy, graph: graph),
            node.id != route.destination,
            let replacement = try? RoutePlanner.plan(
                graph: graph, from: node.id, to: route.destination, preferences: verifiedPreferences),
            replacement.isVerified
        else {
            // Announce "no route" once, not on every retry.
            if events.last?.kind != .noRoute {
                emit(
                    .noRoute, at: reading.time,
                    message:
                        "A reliable replacement route is unavailable. No verified graph connection could be established."
                )
            }
            return
        }
        // Swap in the new route and reset all route-specific tracking state.
        route = replacement
        instructions = RouteInstructions.make(for: replacement)
        if source == .simulation { obstacles = RouteObstacle.placed(on: replacement.coordinates) }
        progress = 0
        speed = 0
        lastProgressTime = nil
        emitted = []
        detector = OffRouteDetector()
        detector.departureMeters = settings.departureMeters
        detector.returnMeters = settings.rejoinMeters
        lastConfirmation = nil
        startedNearOrigin = true  // The walker is already standing at the new route's start.
        status = .following
        arrivalCount = 0
        arrivalStart = nil
        emit(
            .rerouted, at: reading.time, message: "A replacement route has been calculated from the verified junction.")
    }

    // Appends a new event to the log, stamped with the current progress along the route.
    private mutating func emit(_ kind: NavigationEvent.Kind, at time: Date, message: String, distance: Double? = nil) {
        events.append(
            NavigationEvent(
                id: events.count, kind: kind, time: time, message: message,
                progressMeters: progress, distanceToDecision: distance))
    }
}
