// NavigationController.swift
//
// This file is the bridge between the pure navigation engine (`NavigationSession`) and the SwiftUI
// screens. `NavigationSession` only does calculations and never touches hardware, so something else
// has to feed it positions and act on its results; that is this controller's job. When guidance
// starts, it creates a session, keeps the screen from going to sleep, and starts the right position
// source. For live guidance it starts the GPS through `LiveLocationProvider`. For a simulated
// rehearsal it runs a timer that moves a pretend walker along the route at walking pace (1.3 m/s times
// an adjustable speed factor). A repeating background loop also checks for GPS that has gone silent.
// Every new event the session produces is handed to `GuidanceOutput` to be spoken and felt. Because it
// is an `ObservableObject` with `@Published` properties, the screens update automatically as the
// session changes.

import Combine
import Foundation
import UIKit

/// SwiftUI adapter around the pure engine. It owns the live-location lifecycle, the simulated
/// walker used for rehearsals, and keeps the screen awake while guidance is active.
final class NavigationController: ObservableObject {
    @Published private(set) var session: NavigationSession?  // The current (or just finished) walk.
    @Published private(set) var message: String?  // Error text if guidance could not start.
    @Published private(set) var running = false  // True while guidance is actively running.
    let output = GuidanceOutput()
    private let live = LiveLocationProvider()
    private var loop: Task<Void, Never>?  // The repeating timer task.
    // State for the simulated walker: distance travelled, its simulated clock, and the path it follows.
    private var demoMeters = 0.0
    private var demoTime = Date()
    private var demoPath: [MapCoordinate] = []

    var isSimulated: Bool { session?.source == .simulation }

    /// Simulated walks move at an ordinary 1.3 m/s pace times this factor. It can change mid-walk
    /// and is remembered between runs; live guidance ignores it.
    @Published var demoSpeed: Double {
        // Save every change so the chosen speed is restored next time the app opens.
        didSet { UserDefaults.standard.set(demoSpeed, forKey: Self.demoSpeedKey) }
    }
    static let demoSpeeds: ClosedRange<Double> = 1...6  // Allowed speed factors: 1x to 6x.
    private static let demoSpeedKey = "simulatedWalkSpeed"
    private static let walkingPace = 1.3  // Metres per second, a typical walking speed.
    /// The simulated walker reports four times a second so faster walks still glide.
    private static let demoInterval = 0.25

    init() {
        // `double(forKey:)` returns 0 if nothing was saved, which is outside 1...6, so it falls back to 1.
        let saved = UserDefaults.standard.double(forKey: Self.demoSpeedKey)
        var speed = Self.demoSpeeds.contains(saved) ? saved : 1
        #if DEBUG
            // Simulator checks can pass --fast-demo to walk the route four times faster.
            if ProcessInfo.processInfo.arguments.contains("--fast-demo") { speed = 4 }
        #endif
        demoSpeed = speed
    }

    // Begins guidance along `route`, fed by live GPS, a simulation, or a recording.
    func start(graph: CampusGraph, route: PlannedRoute, preferences: RoutePreferences, source: PositionSource) {
        stop()  // End any session that is already running first.
        do {
            // The session initializer throws if live guidance is not permitted on this route.
            session = try NavigationSession(
                graph: graph, route: route, source: source, preferences: preferences, started: Date())
            running = true
            message = nil
            UIApplication.shared.isIdleTimerDisabled = true  // Keep the screen awake during the walk.
            output.announce(session?.events ?? [])  // Speak the "navigation started" event.
            demoMeters = 0
            demoTime = Date()
            demoPath = route.coordinates
            if source == .live {
                // `[weak self]` avoids a retain cycle: the provider holds these closures, and the
                // closures must not keep this controller alive forever.
                live.onPosition = { [weak self] in self?.receive($0, now: Date()) }
                live.onUnavailable = { [weak self] text in self?.uncertain(text) }
                live.start()
            }
            // Live mode ticks every 0.5 s to check GPS freshness; simulation ticks every 0.25 s to move.
            let interval = source == .live ? 0.5 : Self.demoInterval
            loop = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(interval)) } catch { return }
                    guard let self, self.running else { return }
                    self.step()
                }
            }
        } catch { message = error.localizedDescription }
    }

    /// Live mode checks for silent GPS; simulation walks the route at the chosen pace.
    private func step() {
        guard let session else { return }
        if session.source == .live {
            tick()
            return
        }
        // Distance = speed × time. Advance the pretend walker and its clock by one interval.
        demoMeters += Self.walkingPace * demoSpeed * Self.demoInterval
        demoTime = demoTime.addingTimeInterval(Self.demoInterval)
        // Find the point that far along the route and feed it to the engine as a 3 m-accurate fix.
        if let point = MapGeometry.coordinate(at: demoMeters, on: demoPath) {
            receive(NavigationInputs.simulated(time: demoTime, coordinate: point, accuracy: 3), now: demoTime)
        }
    }

    // Feeds one position into the session and announces any new events it produced.
    func receive(_ reading: NavigationPosition, now: Date) {
        guard running else { return }
        let events = session?.receive(reading, now: now) ?? []
        output.announce(events)
        if session?.status == .arrived { finish() }
    }
    // Live-only: lets the session notice that no fresh GPS fix has arrived recently.
    func tick() {
        guard running, session?.source == .live else { return }
        // Remember how many events existed so only the newly added ones are announced.
        let count = session?.events.count ?? 0
        session?.checkFreshness(now: Date())
        output.announce(Array((session?.events ?? []).dropFirst(count)))
    }
    // Called when GPS reports a failure or missing permission.
    func uncertain(_ text: String) {
        guard running else { return }
        let count = session?.events.count ?? 0
        session?.markUncertain(at: Date(), message: text)
        output.announce(Array((session?.events ?? []).dropFirst(count)))
    }
    /// Ends active guidance but keeps the session so the summary can still be shown.
    func stop() {
        output.stop()
        if running { session?.stop(at: Date()) }
        finish()
    }
    /// Clears the finished session and returns Home to route preview.
    func dismiss() {
        stop()
        session = nil
        message = nil
    }
    // Shared clean-up: stop GPS and the timer, and let the screen sleep again.
    private func finish() {
        live.stop()
        loop?.cancel()
        loop = nil
        running = false
        UIApplication.shared.isIdleTimerDisabled = false
    }
}
