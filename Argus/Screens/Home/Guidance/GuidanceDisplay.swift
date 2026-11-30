// GuidanceDisplay.swift
//
// This file makes the guidance screen move smoothly. The navigation engine only updates when a new GPS
// reading arrives, roughly once a second, so if the map marker jumped straight to each new position the
// screen would look jerky. `GuidanceDisplay` runs its own animation loop about 30 times a second. Each
// frame it moves the on-screen progress a small fraction (12%) of the way toward the engine's estimate,
// which is a simple easing technique. Between readings it also uses "dead reckoning": it assumes the
// walker keeps going at their estimated speed for up to two seconds. It also turns the map heading
// gradually toward the direction of the path a few metres ahead, and it animates a new route being
// "drawn in" on the map. This class is only for presentation: nothing here feeds back into the
// engine's guidance decisions. It uses Swift's `@Observable` macro so SwiftUI redraws when its
// values change.

import CoreLocation
import Foundation
import Observation

/// Frame-rate presentation state for guidance. The engine updates about once per GPS fix;
/// this eases the on-screen position, heading and route reveal between fixes so the map glides.
/// It never feeds back into guidance decisions.
@Observable
final class GuidanceDisplay {
    /// Metres along the route shown on screen.
    var progress = 0.0
    /// Map heading in degrees clockwise from north.
    var heading = 0.0
    /// Fraction of the previewed route drawn so far (0...1).
    var reveal = 1.0
    // The animation tasks are not part of the observed state, so changing them does not redraw views.
    @ObservationIgnored private var followTask: Task<Void, Never>?
    @ObservationIgnored private var revealTask: Task<Void, Never>?

    /// Starts easing toward the controller's estimate, extrapolating with the smoothed walking speed.
    func follow(_ controller: NavigationController) {
        followTask?.cancel()
        // Jump straight to the current state first so the animation starts from the right place.
        if let session = controller.session {
            progress = session.progress
            heading = MapGeometry.bearing(at: progress + 6, on: session.route.coordinates)
        }
        // Loop roughly every 33 ms (about 30 frames per second) until cancelled.
        followTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                guard let self, let session = controller.session else { continue }
                self.advance(toward: session)
            }
        }
    }

    func stopFollowing() {
        followTask?.cancel()
        followTask = nil
    }

    /// Draws a newly planned route from its start to its destination.
    func revealRoute() {
        revealTask?.cancel()
        reveal = 0
        revealTask = Task { [weak self] in
            let start = Date()
            let duration = 1.1  // Seconds for the whole draw-in.
            // About 60 frames per second.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard let self else { return }
                let t = min(1, Date().timeIntervalSince(start) / duration)  // Linear time 0...1.
                self.reveal = 1 - pow(1 - t, 3)  // ease-out cubic
                if t >= 1 { return }
            }
        }
    }

    // One animation frame.
    private func advance(toward session: NavigationSession) {
        let path = session.route.coordinates
        var target = session.progress
        if session.status == .following, let last = session.lastProgressTime {
            // Dead reckoning between fixes: keep walking at the estimated pace for up to two seconds.
            let elapsed = min(2, max(0, Date().timeIntervalSince(last)))
            target = min(session.route.distance, session.progress + session.speed * elapsed)
        }
        if session.status == .arrived { target = session.route.distance }
        // Exponential easing: move 12% of the remaining gap each frame.
        progress += (target - progress) * 0.12
        // Look slightly ahead so the camera starts rotating into a turn before the corner.
        let targetHeading = MapGeometry.bearing(at: progress + 6, on: path)
        // Shortest signed angle from current to target heading, in -180...180, so the map turns the
        // short way round (e.g. from 350° to 10° is +20°, not -340°).
        let delta = (targetHeading - heading + 540).truncatingRemainder(dividingBy: 360) - 180
        heading = (heading + delta * 0.06 + 360).truncatingRemainder(dividingBy: 360)
    }
}

// Converts the app's coordinate type to Core Location's, which MapKit views require.
extension MapCoordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
