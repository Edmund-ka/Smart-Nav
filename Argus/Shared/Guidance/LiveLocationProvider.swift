// LiveLocationProvider.swift
//
// This file connects Argus to the iPhone's real GPS through Apple's Core Location framework. Core
// Location works with a delegate pattern: we create a `CLLocationManager`, set this class as its
// delegate, and the system calls our delegate methods whenever new locations arrive, permission
// changes, or an error happens. This class asks for location permission when needed, configures the
// manager for the highest-accuracy navigation mode, and converts each incoming `CLLocation` into the
// app's own `NavigationPosition` type. It then passes positions out through the `onPosition` closure.
// Because live GPS, recorded walks, and simulations all produce the same `NavigationPosition` type,
// the navigation engine itself does not need to know where its input came from.

import CoreLocation
import Foundation

/// Hardware adapter only: Core Location callbacks become the same input used by replay.
// Inherits from NSObject because CLLocationManagerDelegate is an Objective-C protocol.
final class LiveLocationProvider: NSObject, CLLocationManagerDelegate {
    var onPosition: ((NavigationPosition) -> Void)?  // Called for every new GPS fix.
    var onUnavailable: ((String) -> Void)?  // Called with a message when location cannot be used.
    private let manager = CLLocationManager()
    private var running = false  // Ignore callbacks that arrive after `stop()`.
    override init() {
        super.init()
        manager.delegate = self
        // Navigation accuracy enables Apple's sensor-fused positioning; never auto-pause while the
        // walker waits at a crossing or the top of the stairs.
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .fitness  // Tells iOS the user is on foot, not driving.
        manager.distanceFilter = kCLDistanceFilterNone  // Report every update, however small the movement.
        manager.pausesLocationUpdatesAutomatically = false
    }
    func start() {
        running = true
        updatePermission()
    }
    func stop() {
        running = false
        manager.stopUpdatingLocation()
    }
    // Delegate callback: the user granted or revoked permission (e.g. answered the system prompt).
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if running { updatePermission() } }
    // Starts GPS if allowed, asks for permission if the user has not decided yet, or reports a problem.
    private func updatePermission() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        case .notDetermined: manager.requestWhenInUseAuthorization()  // Shows the iOS permission dialog.
        default: onUnavailable?("Location permission is unavailable. Enable it in Settings to continue.")
        }
    }
    // Delegate callback: one or more new locations. iOS can deliver several at once, so all are forwarded.
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard running else { return }
        for position in NavigationInputs.live(locations) { onPosition?(position) }
    }

    // Delegate callback: Core Location could not get a position (e.g. no signal).
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if running { onUnavailable?("Location updates are unavailable. Precise guidance is paused.") }
    }
}
