// NavigationRoute.swift
//
// The plain data types shared by live navigation: a chosen destination, one GPS reading, and a walking
// route with its turn-by-turn steps. They deliberately do not depend on MapKit's classes. `RouteService`
// converts an `MKRoute` into a `NavigationRoute`, and everything after that (progress tracking, off-route
// and arrival detection, speech) works on these types. That keeps the guidance logic testable without
// network access, and lets a future accessibility-aware route provider produce the same type.
//
// The most important calculation here is where each maneuver sits along the route. MapKit reports each
// step's length and its own small polyline, but guidance needs "the turn onto Jefferson Street is 140 m
// from the start of the route". We find that by projecting the first point of each step onto the full
// route polyline, searching only forward from the previous maneuver so steps stay in order even when a
// route crosses itself.

import CoreLocation
import Foundation

/// Where the walker wants to go. Coordinates come from MapKit search, a campus place, or a map press;
/// a building coordinate is a reference point, not a verified entrance.
struct NavigationDestination: Identifiable, Equatable {
    enum Source: String { case search, campus, map }
    let id: String
    let name: String
    let subtitle: String?
    let coordinate: MapCoordinate
    let source: Source
}

/// One location reading, independent of where it came from (Core Location, a simulated walk or a test).
struct LocationSample: Equatable {
    let coordinate: MapCoordinate
    /// Reported error radius in metres. Negative means Core Location considers the fix invalid.
    let horizontalAccuracy: Double
    let timestamp: Date
    /// Direction of travel in degrees from north, when known.
    var course: Double?
    /// Speed in metres per second, when known.
    var speed: Double?
}

/// One turn-by-turn instruction. `maneuverDistance` is how far along the route the instruction applies.
struct NavigationStep: Equatable {
    let instruction: String
    /// Length of this step after its maneuver, as reported by the route provider.
    let distance: Double
    /// Distance from the route start to the point where this step's maneuver happens.
    let maneuverDistance: Double

    var kind: ManeuverKind { ManeuverKind(instruction: instruction) }
}

/// A rough category for choosing an icon and wording. MapKit gives only text, so it is read from that.
enum ManeuverKind: Equatable {
    case depart, turnLeft, turnRight, slightLeft, slightRight, uTurn, straight, arrive

    init(instruction: String) {
        let text = instruction.lowercased()
        if text.isEmpty {
            self = .depart
        } else if text.contains("arrive") || text.contains("destination") {
            self = .arrive
        } else if text.contains("u-turn") || text.contains("make a u") {
            self = .uTurn
        } else if text.contains("slight left") || text.contains("bear left") || text.contains("keep left") {
            self = .slightLeft
        } else if text.contains("slight right") || text.contains("bear right") || text.contains("keep right") {
            self = .slightRight
        } else if text.contains("left") {
            self = .turnLeft
        } else if text.contains("right") {
            self = .turnRight
        } else {
            self = .straight
        }
    }

    /// SF Symbols name for the instruction banner.
    var symbolName: String {
        switch self {
        case .depart: "figure.walk"
        case .turnLeft: "arrow.turn.up.left"
        case .turnRight: "arrow.turn.up.right"
        case .slightLeft: "arrow.up.left"
        case .slightRight: "arrow.up.right"
        case .uTurn: "arrow.uturn.down"
        case .straight: "arrow.up"
        case .arrive: "flag.checkered"
        }
    }
}

/// A walking route as a polyline plus instructions. Built once per route request.
struct NavigationRoute: Identifiable, Equatable {
    /// The provider's step data before maneuver positions are known.
    struct StepInput {
        let instruction: String
        let distance: Double
        /// First coordinate of the step's own polyline, when the provider supplies one.
        let startCoordinate: MapCoordinate?
    }

    let id: UUID
    let coordinates: [MapCoordinate]
    /// Polyline length in metres. Progress is measured on this same polyline, so the two always agree.
    let distance: Double
    /// Provider's walking-time estimate in seconds (0 when unknown).
    let expectedTravelTime: Double
    let steps: [NavigationStep]
    /// Notices from the provider, such as "Route includes stairs". Shown in the preview when present.
    let advisories: [String]

    init(
        id: UUID = UUID(), coordinates: [MapCoordinate], expectedTravelTime: Double, steps: [StepInput],
        advisories: [String] = []
    ) {
        self.id = id
        self.coordinates = coordinates
        self.expectedTravelTime = max(0, expectedTravelTime)
        self.advisories = advisories
        let total = MapGeometry.length(coordinates)
        distance = total

        // Place each maneuver along the polyline. `searchFrom` only moves forward, so step N can never
        // be placed before step N-1 even if the route passes the same corner twice.
        var placed: [NavigationStep] = []
        var searchFrom = 0.0
        var runningTotal = 0.0  // Fallback: the sum of earlier step lengths.
        for step in steps {
            var position = min(runningTotal, total)
            if let start = step.startCoordinate,
                let projection = MapGeometry.project(start, onto: coordinates, within: searchFrom...total)
            {
                position = projection.progress
            }
            position = max(position, searchFrom)
            // MapKit's last step ("The destination is on your right") covers the final leg, so its
            // polyline starts before the end. What it describes happens at the end of the route.
            if ManeuverKind(instruction: step.instruction) == .arrive { position = total }
            placed.append(
                NavigationStep(instruction: step.instruction, distance: step.distance, maneuverDistance: position))
            searchFrom = position
            runningTotal += max(0, step.distance)
        }
        self.steps = placed
    }

    /// Average pace implied by the provider's estimate, or the configured default.
    func walkingSpeed(default fallback: Double) -> Double {
        guard expectedTravelTime > 0, distance > 0 else { return fallback }
        return distance / expectedTravelTime
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

// Converts the app's coordinate type to Core Location's, which MapKit views require.
extension MapCoordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
