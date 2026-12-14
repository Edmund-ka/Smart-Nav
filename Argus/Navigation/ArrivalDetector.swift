// ArrivalDetector.swift
//
// Decides when the walker has arrived. A single "close to the destination" reading is not enough:
// GPS can briefly place someone 10 m from where they are, and a winding route can pass near the
// destination long before it ends. So arrival needs all of these, on several readings in a row:
//
//   • the reading is precise enough (reported accuracy within the preferred limit);
//   • the walker is within the arrival distance of the destination or of the end of the walking route
//     (MapKit's walking route often ends on the nearest walkway, a few metres from a building's pin);
//   • little of the route remains, according to route progress, not just straight-line distance.
//
// Any reading that fails a condition resets the streak. Arrival means "at the end of the mapped
// walking route", never "at a verified entrance".

import Foundation

struct ArrivalDetector {
    let configuration: NavigationConfiguration
    /// Qualifying readings in a row so far.
    private(set) var consecutiveReadings = 0

    init(configuration: NavigationConfiguration = .standard) {
        self.configuration = configuration
    }

    /// Returns true once arrival is confirmed.
    /// - Parameters:
    ///   - distanceToDestination: straight-line metres to the closer of the destination and the route end.
    ///   - distanceRemaining: metres left along the route, from route progress.
    ///   - horizontalAccuracy: the reading's reported error radius.
    mutating func update(distanceToDestination: Double, distanceRemaining: Double, horizontalAccuracy: Double) -> Bool {
        let preciseEnough = horizontalAccuracy >= 0 && horizontalAccuracy <= configuration.maximumPreferredAccuracy
        let qualifies =
            preciseEnough
            && distanceToDestination <= configuration.arrivalDistance
            && distanceRemaining <= configuration.arrivalMaximumRemainingRoute
        consecutiveReadings = qualifies ? consecutiveReadings + 1 : 0
        return consecutiveReadings >= configuration.arrivalConsecutiveReadings
    }

    mutating func reset() { consecutiveReadings = 0 }
}
