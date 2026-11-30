// NavigationChecks.swift
//
// This file contains the main automated checks for map validation, route planning, and the navigation
// engine. It loads the bundled campus graphs and confirms that a normal route is found, that strict
// settings ("verified only", "avoid stairs") correctly refuse routes the data cannot support, and that
// deliberately broken graphs (a missing node, a duplicate node, a negative length) are rejected. It then
// drives `NavigationSession` with simulated positions to check the most important behaviours: delivering
// the same readings in batches of 1 or 4 gives identical events, both right turns and the arrival are
// announced exactly once, staged obstacles are announced in order, one stray GPS reading does not cause
// an off-route warning, inaccurate or out-of-order readings are rejected, and live guidance is refused
// unless the route is verified or walk-reviewed. It also builds a tiny synthetic square-shaped graph to
// test stair avoidance and rerouting from a verified junction, and replays the real November 16 field
// recording to confirm the engine tracks it to the library without false off-route alerts.

import Foundation

/// Synthetic fixtures test decisions, not campus truth. Verified fixture flags are never shipped as campus data.
enum NavigationChecks {
    static func run(resources: URL) throws {
        // --- Routing and validation on the bundled demo graph ---
        let graph = try CampusGraph.load(resources.appending(path: "CampusData/boyd_library_graph.json"))
        let route = try RoutePlanner.plan(graph: graph, from: "trace-0", to: "trace-7")
        precondition(route.steps.count == 7 && !route.isVerified)
        precondition(GraphValidator.validate(graph).errors.isEmpty)
        // The demo data is unverified, so "verified only" must find no route.
        var strict = RoutePreferences()
        strict.verifiedOnly = true
        precondition((try? RoutePlanner.plan(graph: graph, from: "trace-0", to: "trace-7", preferences: strict)) == nil)
        // Stair information is not confirmed as "no", so "avoid stairs" must also find no route.
        var stairFree = RoutePreferences()
        stairFree.avoidStairs = true
        precondition(
            (try? RoutePlanner.plan(graph: graph, from: "trace-0", to: "trace-7", preferences: stairFree)) == nil)
        // Each kind of corruption must produce at least one validation error.
        var broken = graph
        broken.edges[0].to = "missing"
        precondition(!GraphValidator.validate(broken).errors.isEmpty)
        broken = graph
        broken.nodes.append(broken.nodes[0])
        precondition(!GraphValidator.validate(broken).errors.isEmpty)
        broken = graph
        broken.edges[0].lengthMeters = -1
        precondition(!GraphValidator.validate(broken).errors.isEmpty)
        // --- Navigation engine ---
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        // Live guidance on an unverified demo route must be refused.
        precondition((try? NavigationSession(graph: graph, route: route, source: .live, started: start)) == nil)
        // Walks the route at 1 m per second. `speed` groups readings into batches to imitate faster
        // playback; `noisy` moves reading 45 about 55 m north (0.0005° of latitude).
        func run(speed: Int, noisy: Bool = false) throws -> NavigationSession {
            var session = try NavigationSession(graph: graph, route: route, source: .simulation, started: start)
            let count = Int(ceil(route.distance)) + 5
            // Speed changes delivery batches, never the timestamps or number of observations.
            for batch in stride(from: 0, through: count, by: speed) {
                for i in batch..<min(batch + speed, count + 1) {
                    var point = MapGeometry.coordinate(at: Double(i), on: route.coordinates)!
                    if noisy && i == 45 { point.latitude += 0.0005 }
                    let time = start.addingTimeInterval(Double(i))
                    session.receive(
                        NavigationPosition(time: time, coordinate: point, accuracy: 1, source: .simulation), now: time)
                }
            }
            return session
        }
        let normal = try run(speed: 1)
        let fast = try run(speed: 4)
        precondition(normal.events == fast.events, "Replay speed must not change events")
        precondition(normal.events.filter { $0.kind == .turnRight }.count == 2)
        precondition(normal.events.filter { $0.kind == .arrived }.count == 1)
        // Staged obstacles are announced once each, in route order, and before arrival.
        let obstacles = normal.events.filter { $0.kind == .obstacle }
        precondition(obstacles.count == 3, "Stairs, uneven pavement, and the door button should each be announced")
        precondition(obstacles.map(\.progressMeters) == obstacles.map(\.progressMeters).sorted())
        precondition(obstacles.last!.id < normal.events.first { $0.kind == .arrived }!.id)
        // Each spoken alert is at least 10 m from the turn and arrival messages around it.
        let spoken = normal.events.filter { [.turnRight, .turnLeft, .obstacle, .arrived].contains($0.kind) }
        for (a, b) in zip(spoken, spoken.dropFirst()) {
            precondition(b.progressMeters - a.progressMeters >= 10, "\(a.message) and \(b.message) are too close")
        }
        // One stray reading must be rejected as an implausible jump, not cause an off-route warning.
        let noisy = try run(speed: 1, noisy: true)
        precondition(!noisy.events.contains { $0.kind == .offRoute })
        precondition(noisy.rejectedReadings == 1)
        // Five readings with 50 m accuracy (worse than the 30 m limit) give exactly one "uncertain" event.
        var bad = try NavigationSession(graph: graph, route: route, source: .simulation, started: start)
        for i in 0..<5 {
            let time = start.addingTimeInterval(Double(i))
            bad.receive(
                NavigationPosition(time: time, coordinate: route.coordinates[0], accuracy: 50, source: .simulation),
                now: time)
        }
        precondition(bad.status == .uncertain && bad.events.filter { $0.kind == .uncertain }.count == 1)
        // A good reading with an older timestamp than those already seen must still be rejected.
        bad.receive(
            NavigationPosition(time: start, coordinate: route.coordinates[0], accuracy: 1, source: .simulation),
            now: start)
        precondition(bad.acceptedReadings == 0, "Out-of-order fix must be rejected")
        // Standing at the destination without walking the route must not count as arriving.
        var atEnd = try NavigationSession(graph: graph, route: route, source: .simulation, started: start)
        for i in 0..<5 {
            let t = start.addingTimeInterval(Double(i))
            atEnd.receive(
                NavigationPosition(time: t, coordinate: route.coordinates.last!, accuracy: 1, source: .simulation),
                now: t)
        }
        precondition(
            !atEnd.events.contains { $0.kind == .arrived }, "Starting near another endpoint is not a completed journey")
        // --- The walk-reviewed graph and the live-guidance gate ---
        let walked = try CampusGraph.load(resources.appending(path: "CampusData/boyd_library_walked.json"))
        let walkedRoute = try RoutePlanner.plan(graph: walked, from: "trace-0", to: "trace-7")
        // Not fully verified, but permitted because it matches the walk review.
        precondition(!walkedRoute.isVerified && walked.permitsLiveGuidance(for: walkedRoute))
        let live = try NavigationSession(graph: walked, route: walkedRoute, source: .live, started: start)
        precondition(live.events.first!.message.contains("Stairs ahead"))
        precondition(
            (try? RoutePlanner.plan(graph: walked, from: "trace-0", to: "trace-7", preferences: stairFree)) == nil)
        // The review only covers one direction, so the reversed route is not permitted.
        let reversed = try RoutePlanner.plan(graph: walked, from: "trace-7", to: "trace-0")
        precondition(!walked.permitsLiveGuidance(for: reversed))
        // Without the review, live guidance must be refused.
        var unreviewed = walked
        unreviewed.walkReview = nil
        precondition(!unreviewed.permitsLiveGuidance(for: walkedRoute))
        precondition(
            (try? NavigationSession(graph: unreviewed, route: walkedRoute, source: .live, started: start)) == nil)
        try checkRoutingAndRerouting(start: start)
        try checkRecordedWalk(resources: resources, graph: walked, route: walkedRoute)
        print(
            "PASS: graph validation, unknown-data restrictions, live verification gate, shared guidance, two turns, arrival, bad GPS, out-of-order input, and 1x/4x equivalence"
        )
    }

    /// Replays the real November 16 Boyd → Library walk through the walked graph.
    /// Measures how continuously guidance tracks the walker; it is not a ground-truth accuracy test.
    static func checkRecordedWalk(resources: URL, graph: CampusGraph, route: PlannedRoute) throws {
        // Go up two folders from Argus/Resources to the project root, then into ReferenceData.
        let url = resources.deletingLastPathComponent().deletingLastPathComponent().appending(
            path: "ReferenceData/FieldVisits/2026-11-16-boyd-library/9C6FFB3C-2D88-4F64-8704-F2A1EEF0D17D.json")
        let walk = try JSONDecoder().decode(WalkData.self, from: Data(contentsOf: url))
        var session = try NavigationSession(graph: graph, route: route, source: .recording, started: walk.started)
        var following = 0  // Readings after which the engine was in the "following" state.
        var largestBackStep = 0.0  // Biggest backwards correction of progress between readings.
        var largestJump = 0.0  // Biggest forward jump of progress between readings.
        var previous = 0.0
        for input in ReplayInputs.positions(for: walk) {
            session.receive(input, now: input.time)
            if session.status == .following { following += 1 }
            largestBackStep = max(largestBackStep, previous - session.progress)
            largestJump = max(largestJump, session.progress - previous)
            previous = session.progress
        }
        // Print a summary and the full event list so the result can be reviewed by a person.
        let kinds = session.events.map(\.kind)
        let summary =
            "Recorded walk: \(walk.readings.count) fixes, \(session.acceptedReadings) accepted, following on \(following), uncertain events \(kinds.filter { $0 == .uncertain }.count), turns \(kinds.filter { $0 == .turnRight }.count), arrived \(kinds.contains(.arrived)), largest jump \(Int(largestJump)) m, largest back-step \(Int(largestBackStep)) m"
        print(summary)
        for event in session.events {
            print(
                "  \(Int(event.time.timeIntervalSince(walk.started)))s \(event.kind.rawValue) @\(Int(event.progressMeters)) m: \(event.message)"
            )
        }
        precondition(kinds.filter { $0 == .turnRight }.count == 2, "Both right turns should be announced")
        precondition(kinds.contains(.arrived), "The recorded walk ends at the library entrance")
        precondition(!kinds.contains(.offRoute), "The walker stayed on the route")
        precondition(largestBackStep <= 3)  // Matches the engine's 3 m backward-correction limit.
    }

    // A synthetic square graph: n0 → n1 → n2 and n0 → n3 → n2 are two equal-length ways round.
    // Edge e0 (n0–n1) has stairs. Every item is "verified" with obviously fake test evidence.
    static func fixture() -> CampusGraph {
        let coords = [(0.0, 0.0), (0.0, 0.001), (0.001, 0.001), (0.001, 0.0)]
        let nodes = coords.enumerated().map { i, p in
            CampusNode(
                id: "n\(i)", name: "Synthetic fixture \(i)", coordinate: MapCoordinate(latitude: p.0, longitude: p.1),
                isEntrance: i == 2, verification: .verified, checkedBy: "TEST FIXTURE", checkedOn: "not a field survey")
        }
        let pairs = [(0, 1), (1, 2), (0, 3), (3, 2)]
        let edges = pairs.enumerated().map { i, p in
            CampusEdge(
                id: "e\(i)", from: "n\(p.0)", to: "n\(p.1)", geometry: [nodes[p.0].coordinate, nodes[p.1].coordinate],
                lengthMeters: nodes[p.0].coordinate.distance(to: nodes[p.1].coordinate), bidirectional: true,
                stairs: i == 0 ? .yes : .no, crossing: .no, accessible: .yes, restricted: false,
                verification: .verified, source: "Synthetic test", checkedBy: "TEST FIXTURE",
                checkedOn: "not a field survey")
        }
        return CampusGraph(
            schemaVersion: 1, id: "fixture", name: "Synthetic square", version: "1", isDemonstration: false,
            sources: [MapSource(name: "Synthetic", url: "test:fixture", license: "test only", retrieved: "2026-11-16")],
            nodes: nodes, edges: edges)
    }

    static func checkRoutingAndRerouting(start: Date) throws {
        var graph = fixture()
        var preferences = RoutePreferences()
        preferences.avoidStairs = true
        // Avoiding stairs must take the n0 → n3 → n2 side.
        let accessible = try RoutePlanner.plan(graph: graph, from: "n0", to: "n2", preferences: preferences)
        precondition(accessible.steps.map(\.edge.id) == ["e2", "e3"])
        // Removing e3 leaves only the stairs side, so there must be no stair-free route.
        graph.edges.removeLast()
        precondition((try? RoutePlanner.plan(graph: graph, from: "n0", to: "n2", preferences: preferences)) == nil)
        graph = fixture()
        let initial = try RoutePlanner.plan(graph: graph, from: "n0", to: "n2")
        // Whichever equal-cost side was selected, depart down the other side to its verified junction.
        let alternate = initial.steps.first!.end == "n1" ? "n3" : "n1"
        let path = [graph.node("n0")!.coordinate, graph.node(alternate)!.coordinate]
        var session = try NavigationSession(graph: graph, route: initial, source: .simulation, started: start)
        // About 111 m is one side of the square; walk 1 m per second along the wrong side.
        for i in 0...115 {
            let time = start.addingTimeInterval(Double(i))
            let p = MapGeometry.coordinate(at: Double(i), on: path)!
            session.receive(NavigationPosition(time: time, coordinate: p, accuracy: 1, source: .simulation), now: time)
        }
        precondition(session.events.contains { $0.kind == .offRoute })
        precondition(session.events.contains { $0.kind == .rerouted }, "Verified alternate junction should replan")
        // The evaluation must match the off-route event inside a generous window...
        let expected = [
            ExpectedNavigationEvent(kind: .offRoute, earliest: start, latest: start.addingTimeInterval(120))
        ]
        let comparison = NavigationEvaluation.compare(expected: expected, actual: session.events, kinds: [.offRoute])
        precondition(comparison.matched == 1 && comparison.missing.isEmpty)
        // ...and report it as "outside window" when the window is only the start instant.
        let delayed = NavigationEvaluation.compare(
            expected: [ExpectedNavigationEvent(kind: .offRoute, earliest: start, latest: start)],
            actual: session.events, kinds: [.offRoute])
        precondition(delayed.outsideWindow.count == 1)
        print("PASS: stair avoidance, disconnected/no-route graph, verified-junction rerouting, event comparison")
    }
}
