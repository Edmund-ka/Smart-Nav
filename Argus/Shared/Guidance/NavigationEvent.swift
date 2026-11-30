// NavigationEvent.swift
//
// This file defines the basic data types that flow into and out of the navigation engine. A
// `NavigationPosition` is one location reading going in: where the phone is, how accurate the
// reading is, when it was taken, and whether it came from live GPS, a simulation, or a recorded walk.
// A `NavigationEvent` is one result coming out: something worth telling the walker, such as "turn
// left", "you are off route", or "you have arrived", together with its message text and where on the
// route it happened. Because events are plain data, the same event can be spoken, turned into a
// vibration, drawn on screen, saved in a log, or compared in tests. `NavigationSettings` collects every
// tuning number the engine uses (distances, time limits, accuracy limits) in one place so they can be
// calibrated from field tests. `LandmarkObservation` is a placeholder for future camera or wearable
// input and is not used yet.

import Foundation

// Where a position came from. The engine refuses readings whose source does not match its session.
enum PositionSource: String, Codable { case live, simulation, recording }
// One location reading given to the engine.
struct NavigationPosition: Codable {
    var time: Date  // When the sensor took the reading (not when the app received it).
    var coordinate: MapCoordinate
    var accuracy: Double  // Estimated error radius in metres (smaller is better; negative means invalid).
    var source: PositionSource
}

/// Events are data, so speech, haptics, UI, replay, and future wearables can consume the same result.
struct NavigationEvent: Codable, Equatable, Identifiable {
    // Every kind of event the engine can produce.
    enum Kind: String, Codable {
        case started, turnLeft, turnRight, crossing, accessibility, offRoute, rejoined
        case rerouted, noRoute, uncertain, locationRecovered, arrived, stopped, demonstration, obstacle
    }
    let id: Int  // Position in the session's event list (0, 1, 2...).
    let kind: Kind
    let time: Date
    let message: String  // The sentence that is spoken and displayed.
    let progressMeters: Double  // How far along the route the walker was when it happened.
    let distanceToDecision: Double?  // For turns/obstacles: metres remaining until the turn or obstacle.
}

/// Values are prototype parameters, exposed here for calibration rather than hidden in screens.
struct NavigationSettings {
    var turnLeadMeters = 25.0  // Announce a turn when it is this many metres ahead.
    var departureMeters = 12.0  // Distance from the route that counts as having left it.
    var rejoinMeters = 5.0  // Distance from the route that counts as being back on it.
    var maximumAccuracy = 30.0  // Ignore GPS readings with an error radius larger than this.
    var maximumAge = 10.0  // Ignore readings older than this many seconds.
    var maximumGap = 10.0  // A gap longer than this (seconds) between good readings resets confirmations.
    var maximumWalkingSpeed = 4.0  // m/s; a jump faster than this is physically implausible.
    var arrivalRadius = 8.0  // Metres from the destination that count as "arrived".
    var confirmationSeconds = 2.0  // Arrival/departure must hold over at least this many seconds...
    var confirmationReadings = 3  // ...and this many readings, to avoid reacting to one bad fix.
    var rerouteCooldown = 10.0  // Seconds to wait between rerouting attempts.
    /// Fixes this far from the route line still count as on the walkway (GPS error near buildings).
    var matchCorridorMeters = 20.0
    /// Map-matching search window behind/ahead of the current estimate.
    var matchBehindMeters = 15.0
    var matchAheadMeters = 30.0
    /// Guidance begins once a fix matches within this distance of the route start.
    var originMeters = 25.0
    /// Turns passed by up to this distance are still announced.
    var lateAnnouncementMeters = 8.0
    /// Seconds of rejected fixes tolerated before guidance announces uncertainty.
    var uncertainGraceSeconds = 6.0
    /// Upper bound for the smoothed along-route walking speed (m/s).
    var maximumRouteSpeed = 2.5
}

/// Future input contract only. No recognizer or wearable producer is implemented or implied.
// Describes what a future landmark recognizer (e.g. camera on smart glasses) would report.
struct LandmarkObservation: Codable {
    let landmarkID: String
    let confidence: Double  // 0...1 certainty of the recognition.
    let time: Date
    let estimatedCoordinate: MapCoordinate?
    let source: String
}
