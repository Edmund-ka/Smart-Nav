// CurrentLocationService.swift
//
// This file gets a single, fresh GPS position when the user asks "where am I" or when Home needs to
// know where a route should start. It is separate from live guidance and walk recording, which need a
// continuous stream of positions. It follows a privacy-friendly pattern: location permission is only
// requested after the user takes an action that needs it, not as soon as the app opens. It uses Core
// Location's `requestLocation()`, which delivers one position and then stops, saving battery. Cached
// positions older than 60 seconds or with an invalid accuracy are rejected so that routing never starts
// from a stale place. A `status` message, published for the screen and spoken aloud by Home, explains
// what is happening at each step.

import Combine
import CoreLocation

/// Requests a single GPS fix when the user asks; this is separate from walk recording.
final class CurrentLocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?  // The most recent accepted fix.
    @Published private(set) var status = "Choose a destination to get started."
    private let manager = CLLocationManager()
    private var requested = false  // Remembers that the user asked, so a later permission grant continues.
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }
    /// Request permission only after a location action, then ask for one fresh fix.
    func request() {
        requested = true
        status = "Finding your current location…"
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()  // The answer arrives in the callback below.
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: status = "Location is off. Choose a starting point or allow access in Settings."
        }
    }
    // Called when the permission answer arrives; retry the request if the user had asked for a fix.
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if requested { request() }
    }
    // Old cached fixes are rejected; reported accuracy describes the estimate, not verified error.
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Use the newest fix. A negative accuracy means the fix is invalid.
        guard let fix = locations.last, fix.horizontalAccuracy >= 0, abs(fix.timestamp.timeIntervalSinceNow) < 60 else {
            status = "Location is uncertain. Try again or choose a starting point."
            return
        }
        location = fix  // Publishing a new fix changes Home's route key, which replans the route.
        status = "Current location available · reported accuracy \(Int(fix.horizontalAccuracy)) m"
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        status = "Location unavailable. Try again or choose a starting point."
    }
}
