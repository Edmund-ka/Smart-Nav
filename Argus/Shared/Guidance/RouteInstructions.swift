// RouteInstructions.swift
//
// This file works out, once per route, every instruction the walker should hear along the way, and the
// distance from the start where each one applies. Turns are found geometrically: for every corner of
// the route polyline it compares the direction coming in with the direction going out, and if the
// path bends by 40 degrees or more it records a left or right turn. The sign of the angle, found with
// the cross product, tells left from right. It then adds warnings for mapped road crossings and stairs,
// but only on edges that have been verified in the field, because unverified map data must not be
// presented to a walker as a real-world warning. Computing this list in advance means the engine only
// has to compare distances on each GPS reading, instead of redoing the geometry every second.

import Foundation

// One thing to announce, located `meters` from the route start.
struct RouteInstruction {
    let id: String  // Unique ID so each instruction is only announced once.
    let meters: Double
    let kind: NavigationEvent.Kind
    let message: String
}

/// Build direction and mapped-feature instructions once per route, not once per GPS fix.
enum RouteInstructions {
    static func make(for route: PlannedRoute) -> [RouteInstruction] {
        let points = route.coordinates
        var result: [RouteInstruction] = []
        var distance = 0.0  // Distance from the route start to point `i`.
        // Look at every interior point B, with its previous point A and next point C.
        for i in 1..<max(1, points.count - 1) {
            let a = points[i - 1]
            let b = points[i]
            let c = points[i + 1]
            distance += a.distance(to: b)
            // Make a small flat x/y frame. Longitude is scaled by cos(latitude) so x and y use the
            // same units; otherwise east-west angles would be distorted.
            let xScale = cos(b.latitude * .pi / 180)
            let dx = (b.longitude - a.longitude) * xScale  // Incoming direction vector (A→B).
            let dy = b.latitude - a.latitude
            let ex = (c.longitude - b.longitude) * xScale  // Outgoing direction vector (B→C).
            let ey = c.latitude - b.latitude
            // Signed angle between the two vectors: atan2(cross product, dot product).
            let angle = atan2(dx * ey - dy * ex, dx * ex + dy * ey)
            // 40° keeps the walked route's two confirmed right turns (62° and 42°) and ignores its 37° bend.
            if abs(angle) >= 40 * .pi / 180 {
                // Local y points north, so a positive signed angle is a left turn.
                let left = angle > 0
                result.append(
                    RouteInstruction(
                        id: "turn-\(i)", meters: distance,
                        kind: left ? .turnLeft : .turnRight, message: "turn \(left ? "left" : "right")"))
            }
        }
        // Add feature warnings at the start of each edge that has them.
        var start = 0.0  // Distance from the route start to the beginning of the current step.
        for step in route.steps {
            // Candidate map facts can be shown in the data inspector, but cannot become real-world warnings.
            if step.edge.verification == .verified {
                if step.edge.crossing == .yes {
                    result.append(
                        RouteInstruction(
                            id: "crossing-\(step.edge.id)", meters: start, kind: .crossing,
                            message: "Mapped crossing ahead. Check conditions before crossing."))
                }
                if step.edge.stairs == .yes {
                    result.append(
                        RouteInstruction(
                            id: "stairs-\(step.edge.id)", meters: start, kind: .accessibility,
                            message: "Mapped stairs ahead."))
                }
            }
            start += step.edge.lengthMeters
        }
        // Order by distance along the route (ties broken by ID so the order is always the same).
        return result.sorted { $0.meters == $1.meters ? $0.id < $1.id : $0.meters < $1.meters }
    }
}
