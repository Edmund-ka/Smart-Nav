// RoutePlanner.swift
//
// This file finds the best walking route between two places on the campus graph. It uses Dijkstra's
// shortest-path algorithm, where the "cost" of each edge is its length in metres multiplied by
// penalties set in `RoutePreferences`. Preferences work in two ways. Restrictions remove edges
// entirely: restricted paths, inaccessible paths, unverified paths when "verified only" is on, and
// stairs (or paths with unknown stair information) when "avoid stairs" is on. Penalties keep an edge
// usable but make it more expensive, so the planner prefers to avoid road crossings, rough surfaces,
// and steep slopes when a reasonable alternative exists. The result is a `PlannedRoute`, an ordered
// list of steps (edges with a walking direction) plus summary values such as total distance and
// whether every part of it was verified. The file also provides `matchedNode`, which decides whether
// the walker's GPS position is close enough to exactly one verified junction to start a route from it.

import Foundation

/// Restrictions remove edges; preference penalties only change the cost of allowed edges.
struct RoutePreferences: Codable, Equatable {
    var avoidStairs = false
    var allowUnknownAccess = true  // When false, edges with unknown accessibility/stairs are excluded.
    var verifiedOnly = false
    // Cost multipliers: 1.2 means "treat this edge as 20% longer than it really is".
    var crossingMultiplier = 1.2
    var roughSurfaceMultiplier = 1.3
    var steepSlopeMultiplier = 1.4

    // Returns the routing cost of an edge, or `nil` if the edge is not allowed under these preferences.
    func cost(for edge: CampusEdge) -> Double? {
        // Each condition in the `guard` must be true for the edge to be usable. For example
        // `!avoidStairs || edge.stairs == .no` reads "either we don't care about stairs, or this
        // edge definitely has none". Unknown stairs therefore fail when avoiding stairs.
        guard !edge.restricted, edge.accessible != .no,
            !verifiedOnly || edge.verification == .verified,
            !avoidStairs || edge.stairs == .no,
            allowUnknownAccess || (edge.accessible == .yes && edge.stairs != .unknown)
        else { return nil }
        // Initial engineering preferences, not validated accessibility scores.
        var multiplier = 1.0
        if edge.crossing == .yes { multiplier *= crossingMultiplier }
        if ["gravel", "unpaved", "cobblestone", "ground"].contains(edge.surface ?? "") {
            multiplier *= roughSurfaceMultiplier
        }
        if abs(edge.slopePercent ?? 0) > 5 { multiplier *= steepSlopeMultiplier }  // Steeper than a 5% grade.
        return edge.lengthMeters * multiplier
    }

    // Dijkstra's algorithm requires non-negative costs. Multipliers below 1 (or NaN) could make
    // an edge "cheaper than free", so they are rejected.
    var isValid: Bool {
        [crossingMultiplier, roughSurfaceMultiplier, steepSlopeMultiplier].allSatisfy { $0.isFinite && $0 >= 1 }
    }
}

// One step of a route: an edge plus the direction it is walked in. A bidirectional edge stored as
// A→B can be walked B→A, in which case `reversed` is true and the geometry is flipped.
struct RouteStep {
    let edge: CampusEdge
    let reversed: Bool
    var geometry: [MapCoordinate] { reversed ? Array(edge.geometry.reversed()) : edge.geometry }
    var start: String { reversed ? edge.to : edge.from }
    var end: String { reversed ? edge.from : edge.to }
}

// The output of the planner: a complete route from origin to destination.
struct PlannedRoute {
    let graphID: String  // Which graph and version produced this route (checked before live guidance).
    let graphVersion: String
    let origin: String
    let destination: String
    let steps: [RouteStep]
    let cost: Double  // Weighted cost including penalties (not the same as real distance).
    let isDemonstration: Bool
    let hasVerifiedNodes: Bool
    // The whole route as one polyline. Each step's first point equals the previous step's last point,
    // so `dropFirst()` removes that duplicate when joining them.
    var coordinates: [MapCoordinate] {
        guard let first = steps.first else { return [] }
        return first.geometry + steps.dropFirst().flatMap { $0.geometry.dropFirst() }
    }
    // Real walking distance in metres (sum of edge lengths, no penalties).
    var distance: Double { steps.reduce(0) { $0 + $1.edge.lengthMeters } }
    // Fully verified only if it is not a demo, all nodes are verified, and every edge is verified.
    var isVerified: Bool {
        !isDemonstration && hasVerifiedNodes && !steps.isEmpty && steps.allSatisfy { $0.edge.verification == .verified }
    }
    // A text key that uniquely identifies this route, used to tell whether a route has changed.
    var id: String { graphID + ":" + graphVersion + ":" + origin + ":" + destination }
}

// Reasons planning can fail, each with a message that can be shown or spoken to the user.
enum RoutePlanningError: LocalizedError {
    case invalidGraph, invalidPreferences, unknownPlace, samePlace, noRoute
    var errorDescription: String? {
        switch self {
        case .invalidGraph: return "The campus graph did not pass validation."
        case .invalidPreferences: return "Route penalties must be finite and at least one."
        case .unknownPlace: return "This origin or destination is not mapped."
        case .samePlace: return "Choose a different starting point."
        case .noRoute:
            return
                "No mapped path satisfies these accessibility settings. Unknown stair information cannot establish a stair-free route."
        }
    }
}

/// Dijkstra's algorithm: repeatedly settle the cheapest reachable node, then relax its edges.
/// O(V² + E) is deliberately simple for the small campus graph; no external routing service is used.
enum RoutePlanner {
    static func plan(
        graph: CampusGraph, from origin: String, to destination: String,
        preferences: RoutePreferences = RoutePreferences()
    ) throws -> PlannedRoute {
        // Input checks before doing any work.
        guard GraphValidator.validate(graph).errors.isEmpty else { throw RoutePlanningError.invalidGraph }
        guard preferences.isValid else { throw RoutePlanningError.invalidPreferences }
        guard graph.node(origin) != nil, graph.node(destination) != nil else { throw RoutePlanningError.unknownPlace }
        guard origin != destination else { throw RoutePlanningError.samePlace }
        // Build an adjacency list: for each node, the steps that can be taken out of it. Only allowed
        // edges are added. Sorting by ID makes the result deterministic when two routes tie.
        var adjacency: [String: [RouteStep]] = [:]
        for edge in graph.edges.sorted(by: { $0.id < $1.id }) where preferences.cost(for: edge) != nil {
            adjacency[edge.from, default: []].append(RouteStep(edge: edge, reversed: false))
            if edge.bidirectional { adjacency[edge.to, default: []].append(RouteStep(edge: edge, reversed: true)) }
        }
        var costs = [origin: 0.0]  // Best cost found so far to reach each node (tentative distances).
        var previous: [String: RouteStep] = [:]  // The step used to reach each node on its best path.
        var settled = Set<String>()  // Nodes whose cheapest cost is final.
        // Pick the unsettled node with the lowest cost (ties broken by ID). This linear scan is what
        // makes the algorithm O(V²); a priority queue would be faster but is not needed here.
        while let current = costs.keys.filter({ !settled.contains($0) }).min(by: {
            costs[$0]! == costs[$1]! ? $0 < $1 : costs[$0]! < costs[$1]!
        }) {
            if current == destination { break }  // Destination settled: its cost is now optimal.
            settled.insert(current)
            // "Relax" each outgoing edge: if going through `current` is cheaper, record the new best path.
            for step in adjacency[current, default: []] {
                guard !settled.contains(step.end), let weight = preferences.cost(for: step.edge) else { continue }
                let nextCost = costs[current]! + weight
                if nextCost < costs[step.end, default: .infinity] {
                    costs[step.end] = nextCost
                    previous[step.end] = step
                }
            }
        }
        // If the destination never received a cost, it was unreachable with these preferences.
        guard let cost = costs[destination] else { throw RoutePlanningError.noRoute }
        // Rebuild the path by following `previous` backwards from the destination to the origin.
        var steps: [RouteStep] = []
        var cursor = destination
        while cursor != origin {
            guard let step = previous[cursor] else { throw RoutePlanningError.noRoute }
            steps.append(step)
            cursor = step.start
        }
        // Steps were collected end-to-start, so reverse them before returning.
        return PlannedRoute(
            graphID: graph.id, graphVersion: graph.version, origin: origin, destination: destination,
            steps: steps.reversed(), cost: cost, isDemonstration: graph.isDemonstration,
            hasVerifiedNodes: steps.allSatisfy {
                graph.node($0.start)?.verification == .verified && graph.node($0.end)?.verification == .verified
            })
    }

    /// Replanning starts only at a uniquely matched, verified node. No off-graph connector is invented.
    /// This conservative baseline asks the user to reach a known junction rather than snapping across a road.
    static func matchedNode(
        point: MapCoordinate, accuracy: Double, graph: CampusGraph,
        radius: Double = 5
    ) -> CampusNode? {
        // The GPS reading must be accurate to within `radius` metres (5 m by default), and demo maps are never used.
        guard accuracy >= 0, accuracy <= radius, !graph.isDemonstration else { return nil }
        // A node counts as a match only if even the worst case (distance + GPS error) is within the radius.
        let candidates = graph.nodes.filter {
            $0.verification == .verified && $0.coordinate.distance(to: point) + accuracy <= radius
        }
        // Exactly one match is required; if two junctions are close, it is ambiguous, so return nil.
        return candidates.count == 1 ? candidates[0] : nil
    }
}
