// LocationManager.swift
//
// The one Core Location manager behind the map and live navigation. (Walk recording and the sensor
// diagnostics screen keep their own managers because they record raw sensor data on their own tabs.)
//
// Core Location uses the delegate pattern: we create a `CLLocationManager`, set this class as its
// delegate, and iOS calls our methods when permission changes or new readings arrive. Each reading is
// converted to the app's `LocationSample` and published, so SwiftUI views and `NavigationManager` see it.
//
// To save battery the manager runs in one of three modes:
//   • off: nothing running (Home tab hidden, app in the background).
//   • browsing: about 10 m accuracy, an update only after moving 10 m. Enough to show the blue dot,
//     bias search results and start a route.
//   • navigation: best-for-navigation accuracy, every update, plus compass heading.
//
// Permission is "When In Use" only; navigation runs while Argus is open (the screen is kept awake).
// The fallback TSU map region is never published as a location: `latestSample` stays nil until the
// iPhone reports a real fix.

import Combine
import CoreLocation
import UIKit

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Mode { case off, browsing, navigation }

    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    /// Most recent valid reading (accuracy ≥ 0). Nil until the device reports one.
    @Published private(set) var latestSample: LocationSample?
    /// Compass heading in degrees from true north (magnetic when true is unavailable).
    @Published private(set) var heading: Double?
    /// Explains a Core Location failure in plain words, or nil.
    @Published private(set) var problem: String?
    /// True when the user turned on "Precise Location" for Argus; approximate location is ~1-3 km.
    @Published private(set) var hasPreciseAccuracy = true

    private let manager = CLLocationManager()
    private(set) var mode: Mode = .off

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.activityType = .fitness  // On foot, not in a car.
        manager.pausesLocationUpdatesAutomatically = false
        manager.headingFilter = 5  // Degrees; ignore tiny compass wobble.
        hasPreciseAccuracy = manager.accuracyAuthorization == .fullAccuracy
    }

    var isAuthorized: Bool { authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways }
    var isDenied: Bool { authorizationStatus == .denied || authorizationStatus == .restricted }

    /// Shows the iOS permission prompt the first time; does nothing once the user has answered.
    func requestPermissionIfNeeded() {
        if authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    /// Switches between off, browsing and navigation accuracy.
    func setMode(_ newMode: Mode) {
        mode = newMode
        applyMode()
    }

    /// Opens Argus's page in the Settings app so the user can allow location.
    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    /// Waits up to `timeout` seconds for a fresh, usable reading. Used before the first route request,
    /// when the map may have opened only a moment ago.
    func freshSample(maximumAge: TimeInterval = 30, timeout: TimeInterval = 10) async -> LocationSample? {
        if let sample = latestSample, Date().timeIntervalSince(sample.timestamp) <= maximumAge { return sample }
        // In browsing mode iOS only reports after 10 m of movement, so someone standing still never
        // gets a new reading. Restarting updates makes Core Location deliver a current fix right away.
        if isAuthorized, mode != .off {
            manager.stopUpdatingLocation()
            manager.startUpdatingLocation()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let sample = latestSample, Date().timeIntervalSince(sample.timestamp) <= maximumAge { return sample }
            if isDenied || Task.isCancelled { return nil }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    private func applyMode() {
        guard isAuthorized else {
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
            return
        }
        switch mode {
        case .off:
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
        case .browsing:
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = 10
            manager.stopUpdatingHeading()
            manager.startUpdatingLocation()
        case .navigation:
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            manager.distanceFilter = kCLDistanceFilterNone
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        hasPreciseAccuracy = manager.accuracyAuthorization == .fullAccuracy
        if isDenied {
            latestSample = nil
            problem = "Location access is off."
        } else {
            problem = nil
        }
        applyMode()  // Starts updates as soon as permission is granted.
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // iOS may deliver several readings at once; only the newest valid one matters here.
        guard let newest = locations.last(where: { $0.horizontalAccuracy >= 0 }) else { return }
        latestSample = LocationSample(newest)
        problem = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }  // Negative means the compass is unreliable.
        heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // `locationUnknown` is temporary (no fix yet); Core Location keeps trying, so it is not shown.
        if let clError = error as? CLError, clError.code == .locationUnknown { return }
        if let clError = error as? CLError, clError.code == .denied {
            problem = "Location access is off."
        } else {
            problem = "Your location is temporarily unavailable."
        }
    }
}

extension LocationSample {
    /// Converts a Core Location reading, keeping the sensor's own timestamp.
    init(_ location: CLLocation) {
        self.init(
            coordinate: MapCoordinate(location.coordinate),
            horizontalAccuracy: location.horizontalAccuracy,
            timestamp: location.timestamp,
            course: location.course >= 0 ? location.course : nil,
            speed: location.speed >= 0 ? location.speed : nil)
    }
}
