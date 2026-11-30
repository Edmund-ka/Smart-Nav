// ReplayInputs.swift
//
// This file prepares everything needed to replay a recorded walk through the navigation engine. A
// recorded walk (`WalkData`) contains the GPS readings captured during a real field test, and may also
// contain a snapshot of the map and the route's start and end nodes. `session(for:)` builds a
// `NavigationSession` for that walk, using the map stored with the recording when it has one, or the
// bundled demonstration map otherwise. `positions(for:)` turns the recorded readings into engine
// input, and `expectations(for:)` turns the tester's manual marks ("left route", "rejoined route",
// "arrived") into expected events with a plus-or-minus 10 second window, so the replay can be scored by
// `NavigationEvaluation`. The recording's original timestamps are always kept, so how fast the replay
// is played on screen never changes the engine's decisions.

import Foundation

/// Input adapters retain sensor timestamps. Playback speed belongs to the screen, not the engine.
enum ReplayInputs {
    // A session on the bundled demo map, along its trace route from node "trace-0" to "trace-7".
    static func demoSession(source: PositionSource, started: Date) throws -> NavigationSession {
        let graph = try CampusGraph.bundled()
        let route = try RoutePlanner.plan(graph: graph, from: "trace-0", to: "trace-7")
        return try NavigationSession(graph: graph, route: route, source: source, started: started)
    }

    // Uses the map and route saved with the recording if all three values are present; otherwise the demo.
    static func session(for walk: WalkData) throws -> NavigationSession {
        if let graph = walk.graphSnapshot, let from = walk.originNodeID, let to = walk.destinationNodeID {
            let route = try RoutePlanner.plan(graph: graph, from: from, to: to)
            return try NavigationSession(graph: graph, route: route, source: .recording, started: walk.started)
        }
        return try demoSession(source: .recording, started: walk.started)
    }

    static func positions(for walk: WalkData) -> [NavigationPosition] {
        NavigationInputs.recording(walk)
    }

    // Converts the tester's marks into expected events. `compactMap` drops marks that return nil.
    static func expectations(for walk: WalkData) -> [ExpectedNavigationEvent] {
        (walk.marks ?? []).compactMap { mark in
            let kind: NavigationEvent.Kind
            switch mark.label.lowercased() {
            case "left route": kind = .offRoute
            case "rejoined route": kind = .rejoined
            case "arrived": kind = .arrived
            default: return nil  // An unqualified "Turn" cannot establish a left/right expected instruction.
            }
            // Accept the matching engine event anywhere from 10 s before to 10 s after the mark.
            return ExpectedNavigationEvent(
                kind: kind, earliest: mark.time.addingTimeInterval(-10), latest: mark.time.addingTimeInterval(10))
        }
    }
}
