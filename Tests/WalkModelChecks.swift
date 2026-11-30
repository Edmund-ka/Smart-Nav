// WalkModelChecks.swift
//
// This file checks the data model for recorded walks without starting any sensors. It first opens the
// bundled reference recording to make sure older saved walks can still be read, and checks that its
// summary values (duration, distance, average accuracy) are sensible. It then gives the walk a name,
// encodes it to JSON and decodes it again (a "round trip"), and confirms that nothing was lost. Finally
// it builds a tiny walk by hand to test the distance calculation's filters: a normal step of about one
// metre is counted, an impossible jump of over 100 kilometres in one second is ignored, readings with
// poor (100 m) or invalid (negative) accuracy are ignored, and a walk whose end time is before its
// start time reports a duration of zero rather than a negative number.

import Foundation

// Checks the real saved-data models without starting any sensors.
struct WalkModelChecks {
    static func run(sample: URL) throws {
        // The bundled recording must still decode and give sensible summary values.
        let walk = try JSONDecoder().decode(WalkData.self, from: Data(contentsOf: sample))
        precondition(!walk.readings.isEmpty, "Existing bundled recording must remain readable")
        precondition(walk.duration >= 0 && walk.measuredDistance >= 0)
        precondition(walk.meanReportedAccuracy != nil)
        // Encode then decode a renamed copy; the name, readings, and marks must survive.
        var named = walk
        named.name = "Campus accessibility check"
        let roundtrip = try JSONDecoder().decode(WalkData.self, from: JSONEncoder().encode(named))
        precondition(roundtrip.title == named.name)
        precondition(roundtrip.readings.count == walk.readings.count)
        precondition(roundtrip.marks?.count == walk.marks?.count)
        // An empty walk has no mean accuracy and zero distance.
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var fixture = WalkData(id: UUID(), started: start)
        precondition(fixture.meanReportedAccuracy == nil)
        precondition(fixture.measuredDistance == 0)
        // 0.00001° of latitude is about 1.1 m, walked in 2 s: a plausible step that must be counted.
        fixture.readings = [
            WalkReading(time: start, latitude: 36, longitude: -86, accuracyMeters: 5),
            WalkReading(time: start.addingTimeInterval(2), latitude: 36.00001, longitude: -86, accuracyMeters: 5),
        ]
        precondition(fixture.measuredDistance > 1 && fixture.measuredDistance < 2, "Keep plausible pedestrian movement")
        // A one-degree jump (about 111 km) in 1 s must be ignored.
        fixture.readings.append(
            WalkReading(time: start.addingTimeInterval(3), latitude: 37, longitude: -86, accuracyMeters: 5))
        precondition(fixture.measuredDistance < 2, "Reject impossible GPS jump")
        // Making the middle reading poor (100 m) or invalid (-1) removes the only counted segment.
        fixture.readings[1] = WalkReading(
            time: start.addingTimeInterval(2), latitude: 36.00001, longitude: -86, accuracyMeters: 100)
        precondition(fixture.measuredDistance == 0, "Reject distance derived from poor fixes")
        fixture.readings[1] = WalkReading(
            time: start.addingTimeInterval(2), latitude: 36.00001, longitude: -86, accuracyMeters: -1)
        precondition(fixture.measuredDistance == 0, "Negative accuracy means an invalid fix")
        // An end time before the start must not give a negative duration.
        fixture.ended = start.addingTimeInterval(-1)
        precondition(fixture.duration == 0, "Duration cannot be negative")
        print(
            "PASS: legacy recording, named JSON round trip, event preservation, empty metrics, pedestrian movement, GPS jump, poor accuracy and duration"
        )
    }
}
