// GraphValidator.swift
//
// This file checks a campus graph for problems before the app is allowed to route on it. It produces
// a report with two lists. Errors are structural problems that would make routing wrong or unsafe,
// such as duplicate IDs, edges that point to missing nodes, invalid coordinates, a stored length that
// disagrees with the drawn geometry, or a "verified" item with no record of who checked it. Any error
// causes the map to be rejected. Warnings are things the user should know about but that do not break
// the data, such as isolated nodes, the graph being split into disconnected pieces, edges that still
// need field verification, or the map being a demonstration. The connectivity check uses a
// depth-first search to count connected components of the graph.

import Foundation

// The result of validation: a list of blocking errors and a list of non-blocking warnings.
struct GraphValidationReport {
    var errors: [String] = []
    var warnings: [String] = []
    // One text block with a count line followed by every message, used by the Campus Data screen.
    var summary: String {
        (["\(errors.count) errors · \(warnings.count) warnings"] + errors + warnings).joined(separator: "\n")
    }
}

/// Reject structural corruption before routing; disconnected coverage remains a visible warning.
enum GraphValidator {
    static func validate(_ graph: CampusGraph) -> GraphValidationReport {
        var result = GraphValidationReport()
        // --- Whole-graph checks ---
        if graph.schemaVersion != 1 { result.errors.append("Unsupported graph schema.") }
        if graph.id.isEmpty || graph.version.isEmpty || graph.nodes.isEmpty || graph.edges.isEmpty {
            result.errors.append("Graph identity, version, nodes, and edges are required.")
        }
        // Every data source must be fully documented (name, URL, license, retrieval date).
        if graph.sources.isEmpty
            || graph.sources.contains(where: {
                $0.name.isEmpty || $0.url.isEmpty || $0.license.isEmpty || $0.retrieved.isEmpty
            })
        {
            result.errors.append("Every dataset needs source, URL, license, and retrieval date.")
        }
        // --- Node checks ---
        // Sets remember IDs already seen. `insert(...).inserted` is false when the value was
        // already in the set, which is how duplicates are detected in a single pass.
        var ids = Set<String>()
        var placeIDs = Set<String>()
        for node in graph.nodes {
            if node.id.isEmpty || !ids.insert(node.id).inserted {
                result.errors.append("Duplicate/empty node ID: \(node.id)")
            }
            if !node.coordinate.isValid { result.errors.append("Invalid coordinate: \(node.id)") }
            // Two nodes cannot both claim to be the same destination place.
            if let place = node.placeID, !placeIDs.insert(place).inserted {
                result.errors.append("Duplicate place ID: \(place)")
            }
            // "Verified" must be backed by evidence; `?? ""` treats a missing value as empty.
            if node.verification == .verified && ((node.checkedBy ?? "").isEmpty || (node.checkedOn ?? "").isEmpty) {
                result.errors.append("Verified node lacks survey evidence: \(node.id)")
            }
        }
        // --- Edge checks ---
        var edgeIDs = Set<String>()
        // Adjacency list (node ID -> set of neighbouring node IDs), built here for the connectivity check.
        var neighbors: [String: Set<String>] = [:]
        for edge in graph.edges {
            if edge.id.isEmpty || !edgeIDs.insert(edge.id).inserted {
                result.errors.append("Duplicate/empty edge ID: \(edge.id)")
            }
            // Both ends of the edge must exist; otherwise skip the remaining checks for this edge.
            guard let from = graph.node(edge.from), let to = graph.node(edge.to) else {
                result.errors.append("Missing node reference: \(edge.id)")
                continue
            }
            // A line needs at least two valid points. `\.isValid` is a key path used as a function.
            if edge.geometry.count < 2 || !edge.geometry.allSatisfy(\.isValid) {
                result.errors.append("Invalid geometry: \(edge.id)")
                continue
            }
            // Recompute the length from the coordinates and compare with the stored value.
            let measured = MapGeometry.length(edge.geometry)
            if !edge.lengthMeters.isFinite || edge.lengthMeters <= 0 || measured <= 0 || edge.from == edge.to {
                result.errors.append("Invalid/zero length: \(edge.id)")
            }
            // Allowed tolerance is 1 m or 5% of the length, whichever is larger.
            if abs(measured - edge.lengthMeters) > max(1, measured * 0.05) {
                result.errors.append("Stored length disagrees with geometry: \(edge.id)")
            }
            // The drawn line must start within 1 m of its `from` node and end within 1 m of its `to` node.
            if edge.geometry.first!.distance(to: from.coordinate) > 1
                || edge.geometry.last!.distance(to: to.coordinate) > 1
            {
                result.errors.append("Geometry does not meet its nodes: \(edge.id)")
            }
            // Optional numbers are only checked when present.
            if let slope = edge.slopePercent, !slope.isFinite || abs(slope) > 100 {
                result.errors.append("Invalid slope: \(edge.id)")
            }
            if let width = edge.widthMeters, !width.isFinite || width <= 0 {
                result.errors.append("Invalid path width: \(edge.id)")
            }
            if edge.source.isEmpty { result.errors.append("Missing edge source: \(edge.id)") }
            if edge.verification == .verified && ((edge.checkedBy ?? "").isEmpty || (edge.checkedOn ?? "").isEmpty) {
                result.errors.append("Verified edge lacks survey evidence: \(edge.id)")
            }
            // Record the connection in both directions (connectivity ignores one-way restrictions).
            neighbors[edge.from, default: []].insert(edge.to)
            neighbors[edge.to, default: []].insert(edge.from)
        }
        // --- Connectivity warnings ---
        for node in graph.nodes where neighbors[node.id, default: []].isEmpty {
            result.warnings.append("Isolated \(node.isEntrance ? "entrance" : "node"): \(node.id)")
        }
        // Count components without fabricating links between nearby but separate paths.
        // Algorithm: take any unvisited node, flood outward with a stack (depth-first search) removing
        // every node reached, and count one component. Repeat until no nodes remain. Sorting makes the
        // order deterministic so the result is the same every run.
        var remaining = Set(graph.nodes.map(\.id))
        var components = 0
        while let first = remaining.sorted().first {
            components += 1
            var stack = [first]
            while let current = stack.popLast() {
                // `remove` returns nil if the node was already visited, so skip it.
                guard remaining.remove(current) != nil else { continue }
                stack.append(contentsOf: neighbors[current, default: []])
            }
        }
        if components > 1 {
            result.warnings.append("\(components) disconnected components; no proximity links were added.")
        }
        // --- Data-quality warnings ---
        let unverified = graph.edges.filter { $0.verification != .verified }.count
        if unverified > 0 { result.warnings.append("\(unverified) edges require field verification.") }
        if graph.isDemonstration { result.warnings.append("Demonstration dataset; unavailable for live guidance.") }
        return result
    }
}
