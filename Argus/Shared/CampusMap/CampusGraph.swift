// CampusGraph.swift
//
// This file defines the core data model of Argus: the campus map stored as a graph. A graph is a
// set of nodes (points such as junctions, doors, and building entrances) joined by edges (walkable
// path segments between two nodes). Every type here is `Codable`, which means Swift can turn it to
// and from JSON automatically, so the same file produced by the Python importer scripts can be read
// directly by the iPhone app. Besides geometry, each node and edge carries accessibility facts
// (stairs, crossings, surface, slope) and evidence about who checked it and when, because the app
// must never claim a path is safe for a blind or low-vision walker unless someone verified it in the
// field. The `CampusGraph` struct also contains the rule that decides whether a planned route may be
// used for live GPS guidance, and helpers to load the bundled map files from the app bundle.

import Foundation

/// Verification describes evidence, not an accessibility score. Imported data is always candidate.
// `verified` = someone walked and checked it; `candidate` = imported (e.g. from OpenStreetMap) but
// not yet checked; `unknown` = no information. The raw String values match the JSON text exactly.
enum VerificationStatus: String, Codable { case verified, candidate, unknown }
// A three-valued answer for map facts. Using `unknown` instead of a Bool prevents the app from
// silently treating missing data as "no stairs" or "accessible".
enum MapFact: String, Codable { case yes, no, unknown }

// Where a dataset came from. Recording the license and retrieval date is required by the validator
// so that every map can be traced back to its source (for example OpenStreetMap under ODbL).
struct MapSource: Codable {
    var name: String
    var url: String
    var license: String
    var retrieved: String
}

// A node is a single point on the campus graph: a path junction, a door, or a building entrance.
// `Identifiable` lets SwiftUI lists tell nodes apart using the `id` property.
struct CampusNode: Codable, Identifiable {
    var id: String
    var name: String  // Human-readable name shown or spoken to the user.
    var coordinate: MapCoordinate  // Latitude/longitude of the point.
    var kind: String?  // Optional category, e.g. "entrance" or "junction".
    var spokenDescription: String?  // Extra words read aloud on arrival (e.g. "double glass doors").
    var doorType: String?
    var openingHours: String?
    var accessibleEntrance: MapFact?
    var isEntrance: Bool  // True when this node is the doorway of a building.
    var placeID: String?  // Links an entrance node to a destination place (e.g. "library").
    var verification: VerificationStatus
    var checkedBy: String?  // Who surveyed it; required when `verification == .verified`.
    var checkedOn: String?  // When it was surveyed; also required for verified nodes.
}

// An edge is one walkable path segment connecting two nodes (`from` and `to`, given by node IDs).
struct CampusEdge: Codable, Identifiable {
    var id: String
    var from: String  // ID of the starting node.
    var to: String  // ID of the ending node.
    var geometry: [MapCoordinate]  // The polyline of the path, so curves are drawn and measured correctly.
    var lengthMeters: Double  // Stored length; the validator checks it agrees with `geometry`.
    var bidirectional: Bool  // If true the path can be walked in both directions.
    var stairs: MapFact
    var crossing: MapFact  // Whether the segment crosses a road.
    var accessible: MapFact
    var widthMeters: Double?
    var surface: String?  // e.g. "paved", "gravel"; rough surfaces cost more in the route planner.
    var slopePercent: Double?
    var restricted: Bool  // Restricted edges (e.g. private or closed paths) are never used for routing.
    var verification: VerificationStatus
    var source: String  // Which dataset this edge came from.
    var checkedBy: String?
    var checkedOn: String?
}

/// Versioned graph format shared by the Python importer, validator, planner, and iPhone.
// A walk review is a record that a person physically walked one specific route (origin to
// destination, following these exact edges in this order) and wrote down evidence. It allows a
// route built from candidate data to be tested with live GPS without pretending every edge was surveyed.
struct WalkRouteReview: Codable {
    var origin: String
    var destination: String
    var edgeIDs: [String]  // The exact ordered list of edges that were walked.
    var observer: String
    var date: String
    var evidence: String
}

// The whole map: metadata, sources, and the lists of nodes and edges.
struct CampusGraph: Codable {
    var schemaVersion: Int  // File-format version; the validator only accepts version 1.
    var id: String
    var name: String
    var version: String  // Data version; routes remember it so a stale route can be detected.
    var isDemonstration: Bool  // Demo datasets can be shown on screen but never used for live guidance.
    var sources: [MapSource]
    var nodes: [CampusNode]
    var edges: [CampusEdge]
    // Optional, with a default of `nil` when the value is not set in code.
    var walkReview: WalkRouteReview? = nil

    /// A walked route can be tested with live GPS without claiming independently surveyed geometry.
    /// Review authorizes only this direction and exact ordered edge sequence, never other campus paths.
    func permitsLiveGuidance(for route: PlannedRoute) -> Bool {
        // The route must come from this exact graph and version, and the graph must not be a demo.
        guard !isDemonstration, route.graphID == id, route.graphVersion == version else { return false }
        // A route whose every node and edge is verified is always allowed.
        if route.isVerified { return true }
        // Otherwise there must be a walk review with real evidence filled in.
        guard let review = walkReview, !review.observer.isEmpty, !review.date.isEmpty, !review.evidence.isEmpty else {
            return false
        }
        // ...and the planned route must match the reviewed one exactly: same start, same end, and the
        // same edges in the same order. Any other route through campus is rejected.
        return route.origin == review.origin && route.destination == review.destination
            && route.steps.map { $0.edge.id } == review.edgeIDs
    }

    // Loads the map the Home screen uses by default: the walked Boyd-to-Library route bundled in the app.
    static func homeMap() throws -> Self {
        // `Bundle.main.url` finds a resource file that was copied into the app when it was built.
        guard let url = Bundle.main.url(forResource: "boyd_library_walked", withExtension: "json") else {
            throw GraphLoadError.invalid("Walked campus route is missing.")
        }
        return try load(url)
    }

    // Looks up a node by its ID (a simple linear search, fine for a small campus graph).
    func node(_ id: String) -> CampusNode? { nodes.first { $0.id == id } }

    /// The start of the walk-reviewed route that ends at `destination`. Home uses it when the
    /// walker's own position cannot be matched to a verified junction, and tells them how far away it is.
    func reviewedOrigin(endingAt destination: String) -> CampusNode? {
        guard let review = walkReview, review.destination == destination else { return nil }
        return node(review.origin)
    }
    // Finds the entrance node that belongs to a destination place, e.g. the library's front door.
    func entrance(for placeID: String) -> CampusNode? { nodes.first { $0.placeID == placeID && $0.isEntrance } }

    // Reads a graph file (JSON or GeoJSON), then validates it. A graph with any validation errors is
    // rejected with an error message instead of being used, so corrupt data can never reach routing.
    static func load(_ url: URL) throws -> Self {
        let graph = try GraphFileFormat.decode(Data(contentsOf: url))
        let report = GraphValidator.validate(graph)
        guard report.errors.isEmpty else { throw GraphLoadError.invalid(report.errors.joined(separator: "\n")) }
        return graph
    }

    // Loads the original bundled demonstration graph of the Boyd-to-Library area.
    static func bundled() throws -> Self {
        guard let url = Bundle.main.url(forResource: "boyd_library_graph", withExtension: "json") else {
            throw GraphLoadError.invalid("Bundled campus graph is missing.")
        }
        return try load(url)
    }
}

// The error thrown when a map file is missing or fails validation. Conforming to `LocalizedError`
// lets the UI show `errorDescription` as a readable message.
enum GraphLoadError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        // `if case` pulls the associated message out of the enum value.
        if case .invalid(let message) = self { return message }
        return nil
    }
}
