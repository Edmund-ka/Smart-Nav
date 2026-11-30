// WalkData.swift
//
// This file defines the data saved when a real walk is recorded, and therefore the JSON file format
// of a recording. A `WalkData` holds everything about one walk: when it started and ended, its name,
// every GPS reading (`WalkReading`), compass readings (`CompassReading`), motion sensor samples
// (`MotionReading`), and the moments the tester marked by hand (`WalkMark`), such as "left route".
// Newer recordings can also store a snapshot of the campus map and the route's start and end, so the
// walk can be replayed against exactly the same map even after the map is updated. Many fields are
// optional, which means older recordings saved before those fields existed can still be opened. The
// struct also calculates summary values: a display title, the average reported GPS accuracy, the
// duration, and a measured distance that adds up the GPS segments while skipping poor readings and
// physically impossible jumps so noise does not inflate the total.

import CoreLocation
import Foundation

/// Codable models define the saved JSON format. Optional fields keep older walks readable.
// One GPS reading. The optional values are nil when Core Location reported them as unavailable.
struct WalkReading: Codable {
    let time: Date
    let latitude: Double
    let longitude: Double
    let accuracyMeters: Double  // Horizontal accuracy radius reported by iOS.

    // Several properties of the same type can be declared on one line.
    var altitudeMeters, verticalAccuracyMeters: Double?
    var speedMetersPerSecond, speedAccuracyMetersPerSecond: Double?
    var courseDegrees, courseAccuracyDegrees: Double?  // Direction of travel.
    var simulatedBySoftware: Bool?  // True if the position came from a simulator or spoofing tool.

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Compass direction and the uncertainty reported by Core Location.
struct CompassReading: Codable {
    let time: Date
    let magneticDegrees: Double  // Relative to magnetic north.
    let trueDegrees: Double?  // Relative to true (geographic) north, when available.
    let accuracyDegrees: Double
}

/// Motion samples share wall-clock timestamps with GPS for later replay and comparison.
struct MotionReading: Codable {
    let time: Date
    // Each vector uses the phone’s x, y, z axes. Acceleration and gravity are measured in g.
    let accelerationG, gravityG, rotationRadiansPerSecond: [Double]
    // Orientation as a quaternion (x, y, z, w), a 4-number way to represent 3D rotation without gimbal lock.
    let attitudeQuaternionXYZW: [Double]
}

/// A timestamped event the user marks during a real walk.
struct WalkMark: Codable {
    let time: Date
    let label: String  // e.g. "Turn", "Left route", "Rejoined route", "Arrived".
}

/// One saved walk, including raw fixes and optional measurements introduced in later versions.
struct WalkData: Codable, Identifiable {
    let id: UUID  // A unique ID, also used as the file name.
    let started: Date
    var ended: Date?
    var compass: [CompassReading]?
    var motion: [MotionReading]?
    var marks: [WalkMark]?
    var readings: [WalkReading] = []
    var name: String?
    // Optional metadata preserves compatibility with existing recordings. A snapshot makes replay reproducible after map updates.
    var schemaVersion: Int?
    var routeID: String?
    var graphSnapshot: CampusGraph?
    var originNodeID: String?
    var destinationNodeID: String?

    // The user's name for the walk, or its start date and time if unnamed.
    var title: String {
        if let name, !name.isEmpty { return name }
        return started.formatted(date: .abbreviated, time: .shortened)
    }
    // Average of all reported GPS accuracies (the arithmetic mean), or nil if there are no readings.
    var meanReportedAccuracy: Double? {
        guard !readings.isEmpty else { return nil }
        let total: Double = readings.reduce(0.0) { $0 + $1.accuracyMeters }
        return total / Double(readings.count)
    }
    // Uses the end time, or the last reading if the walk never ended cleanly; never negative.
    var duration: TimeInterval { max(0, (ended ?? readings.last?.time ?? started).timeIntervalSince(started)) }
    /// Sum plausible GPS segments. The 25 m accuracy and 4 m/s speed limits are configured filters.
    var measuredDistance: Double {
        // Pair each reading with the next one and add up the distances between them.
        zip(readings, readings.dropFirst()).reduce(0) { total, pair in
            // Ignore very poor fixes and impossible jumps rather than inflating the distance.
            let (a, b) = pair
            let elapsed = b.time.timeIntervalSince(a.time)
            // Apple's CLLocation distance, measured on the Earth's surface in metres.
            let distance = CLLocation(latitude: a.latitude, longitude: a.longitude).distance(
                from: CLLocation(latitude: b.latitude, longitude: b.longitude))
            // Skip the segment if time did not move forward, either fix is worse than 25 m,
            // or the implied speed (distance ÷ time) is faster than 4 m/s.
            guard elapsed > 0, (0...25).contains(a.accuracyMeters), (0...25).contains(b.accuracyMeters),
                distance / elapsed <= 4
            else { return total }
            return total + distance
        }
    }
}
