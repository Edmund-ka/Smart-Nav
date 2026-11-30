// CampusPlace.swift
//
// This file defines `CampusPlace`, a destination the walker can choose on the Home screen, such as the
// TSU Library or Boyd Hall. Each place has an ID, a display name, a short detail line, a coordinate,
// and an SF Symbols icon name. It can produce Apple MapKit types (`CLLocationCoordinate2D` and
// `MKMapItem`) so the place can be drawn on a map or handed to Apple Maps. Two places are built in.
// The extension at the bottom builds the destination list from whatever campus graph is loaded
// instead: every entrance node that is linked to a place becomes a destination. That means importing
// a new map can add new destinations without changing any screen code.

import MapKit

/// A supported campus destination. Coordinates are reference points, not surveyed entrances.
// `Hashable` lets a place be used in sets and as a selection value in SwiftUI pickers.
struct CampusPlace: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let latitude: Double
    let longitude: Double
    let icon: String  // SF Symbols name, e.g. "books.vertical.fill".
    // Computed properties converting to MapKit's own types.
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var mapItem: MKMapItem {
        let item = MKMapItem(location: CLLocation(latitude: latitude, longitude: longitude), address: nil)
        item.name = name
        return item
    }
    // The built-in destinations, used when no graph is loaded.
    static let places = [
        CampusPlace(
            id: "library", name: "TSU Library", detail: "Campus destination · entrance unverified",
            latitude: 36.1658098, longitude: -86.8283436, icon: "books.vertical.fill"),
        CampusPlace(
            id: "boyd", name: "Boyd Hall", detail: "Campus destination · entrance unverified", latitude: 36.1654389,
            longitude: -86.8275056, icon: "building.2.fill"),
    ]
}

// Imported graphs can add destinations without adding another screen or route algorithm.
extension CampusPlace {
    static func available(in graph: CampusGraph?) -> [CampusPlace] {
        guard let graph else { return places }
        // Every entrance node with a place ID becomes a destination. The `!` is safe because the
        // filter has already checked that `placeID` is not nil.
        return graph.nodes.filter { $0.isEntrance && $0.placeID != nil }.map { node in
            CampusPlace(
                id: node.placeID!, name: node.name, detail: "Entrance · \(node.verification.rawValue)",
                latitude: node.coordinate.latitude, longitude: node.coordinate.longitude,
                // Reuse the built-in icon when the place is known, otherwise a generic building icon.
                icon: places.first { $0.id == node.placeID }?.icon ?? "building.2.fill")
        }
    }
}
