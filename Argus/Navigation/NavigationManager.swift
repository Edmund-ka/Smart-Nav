// NavigationManager.swift
//
// Coordinates one journey from destination to arrival. It owns the journey's state and connects the
// parts that do the real work:
//
//   destination ─▶ RouteService (MapKit walking route) ─▶ route preview
//   Start ─▶ LocationManager (navigation accuracy) ─▶ RouteGuidanceEngine ─▶ outputs:
//            • speak            ─▶ SpeechManager
//            • requestReroute   ─▶ RouteService again, from the current position
//            • arrived          ─▶ stop tracking, show the arrival card
//
// The screens only read the published values and call the public methods; no navigation decisions are
// made inside a SwiftUI view.
//
// Live navigation uses real GPS readings only. "Simulate walk" is a separate, clearly labelled testing
// mode: it generates readings along the current route once per second and feeds them through exactly
// the same engine, so turns, speech and arrival behave as they would on a real walk. While simulating,
// GPS readings are ignored.
//
// Asynchronous safety: every route request is a cancellable `Task` tagged with an ID. When the
// destination changes or the journey ends, the old task is cancelled and, if its answer still
// arrives, the ID no longer matches and the answer is discarded.

import Combine
import Foundation
import UIKit

final class NavigationManager: ObservableObject {
    @Published private(set) var state: NavigationState = .idle
    @Published private(set) var destination: NavigationDestination?
    @Published private(set) var route: NavigationRoute?
    @Published private(set) var progress: RouteProgress?
    /// When the route was calculated; used for the preview's arrival-time estimate.
    @Published private(set) var routeCalculatedAt: Date?
    /// A recoverable problem during guidance (for example rerouting failed), with a retry button.
    @Published private(set) var guidanceProblem: String?
    @Published private(set) var isSimulating = false
    @Published private(set) var readingQuality: RouteGuidanceEngine.ReadingQuality = .none
    @Published private(set) var lastReadingTime: Date?
    /// Simulated walking speed multiplier (1× = 1.4 m/s).
    @Published var simulationSpeed = 1.0

    let location: LocationManager
    let speech: SpeechManager
    let configuration: NavigationConfiguration
    private let routeService: RouteProviding

    private var engine: RouteGuidanceEngine?
    private var routeTask: Task<Void, Never>?
    private var routeRequestID = UUID()
    private var rerouteTask: Task<Void, Never>?
    private var simulationTask: Task<Void, Never>?
    private var simulatedDistance = 0.0
    private var lastSample: LocationSample?
    private var locationSubscription: AnyCancellable?

    init(
        location: LocationManager = LocationManager(), speech: SpeechManager = SpeechManager(),
        routeService: RouteProviding = MapKitRouteService(), configuration: NavigationConfiguration = .standard
    ) {
        self.location = location
        self.speech = speech
        self.routeService = routeService
        self.configuration = configuration
        // Every new GPS reading is offered to the engine; it ignores them unless guiding.
        locationSubscription = location.$latestSample
            .compactMap { $0 }
            .sink { [weak self] sample in self?.receiveLiveSample(sample) }
    }

    // MARK: Search and route preview

    func beginSearch() { state = state.applying(.beginSearch) }

    func cancelSearch() { state = state.applying(.cancelSearch) }

    /// Chooses a destination and requests a walking route to it from the current location.
    func select(_ newDestination: NavigationDestination) {
        guard !state.isGuiding else { return }
        destination = newDestination
        requestRoute()
    }

    /// Requests (or re-requests) a route to the selected destination.
    func requestRoute() {
        guard let destination, !state.isGuiding else { return }
        routeTask?.cancel()
        route = nil
        progress = nil
        state = state.applying(.requestRoute)
        let requestID = UUID()
        routeRequestID = requestID
        routeTask = Task { [weak self] in
            guard let self else { return }
            // Wait briefly for a first GPS fix if the map has only just opened.
            guard let origin = await self.location.freshSample() else {
                guard self.routeRequestID == requestID else { return }
                let reason =
                    self.location.isDenied
                    ? "Turn on location access to get walking directions from where you are."
                    : "Your current location is unavailable. Move to an open area and try again."
                self.state = self.state.applying(.routeFailed(reason))
                return
            }
            do {
                let newRoute = try await self.routeService.walkingRoute(from: origin.coordinate, to: destination)
                // Discard the answer if the destination changed or the user cancelled meanwhile.
                guard self.routeRequestID == requestID, !Task.isCancelled else { return }
                self.route = newRoute
                self.routeCalculatedAt = Date()
                self.progress = RouteProgressTracker(route: newRoute, configuration: self.configuration).initialProgress
                self.state = self.state.applying(.routeReady)
            } catch {
                guard self.routeRequestID == requestID, !Task.isCancelled else { return }
                let message = (error as? LocalizedError)?.errorDescription ?? "The route could not be calculated."
                self.state = self.state.applying(.routeFailed(message))
            }
        }
    }

    // MARK: Navigation

    /// Starts guidance on the previewed route. `simulated` walks the route automatically for testing.
    func startNavigation(simulated: Bool = false) {
        guard state == .routePreview, let route, let destination else { return }
        var newEngine = RouteGuidanceEngine(route: route, destination: destination, configuration: configuration)
        let opening = newEngine.startAnnouncement()
        engine = newEngine
        progress = newEngine.progress
        guidanceProblem = nil
        lastSample = nil
        lastReadingTime = nil
        readingQuality = .none
        isSimulating = simulated
        state = state.applying(.startNavigation)
        UIApplication.shared.isIdleTimerDisabled = true  // Keep the screen on during the walk.
        speech.stop()
        speech.announce(opening)
        if simulated {
            startSimulation()
        } else {
            location.setMode(.navigation)
            // Use the reading we already have, if it is recent, so the first instruction updates at once.
            if let sample = location.latestSample { receiveLiveSample(sample) }
        }
    }

    /// Ends the journey from any state and clears everything, ready for a new destination.
    func endNavigation() {
        let wasGuiding = state.isGuiding
        routeTask?.cancel()
        rerouteTask?.cancel()
        stopSimulation()
        routeRequestID = UUID()  // Invalidate any answer still on its way.
        engine = nil
        route = nil
        destination = nil
        progress = nil
        routeCalculatedAt = nil
        guidanceProblem = nil
        lastSample = nil
        lastReadingTime = nil
        readingQuality = .none
        isSimulating = false
        speech.stop()
        if wasGuiding { speech.announce("Navigation ended.") }
        state = state.applying(.end)
        location.setMode(.browsing)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// The Repeat button.
    func repeatInstruction() {
        guard let engine else { return }
        speech.repeatInstruction(engine.currentInstruction)
    }

    /// Text of the current instruction, for the banner's accessibility label.
    var currentInstruction: String? { engine?.currentInstruction }

    /// Manual "Try again" after a failed reroute. Bypasses the cooldown but never runs two requests.
    func retryReroute() {
        guard state.isGuiding, let sample = lastSample, var current = engine, !current.isRerouteInFlight else { return }
        current.beginRerouteRequest(at: Date())
        engine = current
        reroute(from: sample)
    }

    // MARK: Readings

    private func receiveLiveSample(_ sample: LocationSample) {
        guard !isSimulating else { return }
        process(sample, now: Date())
    }

    /// Feeds one reading to the engine and acts on its outputs.
    private func process(_ sample: LocationSample, now: Date) {
        guard state.isGuiding, var current = engine else { return }
        let outputs = current.process(sample, now: now)
        engine = current
        progress = current.progress
        readingQuality = current.lastReadingQuality
        if current.lastReadingQuality != .rejected {
            lastSample = sample
            lastReadingTime = sample.timestamp
        }

        var sentences: [String] = []
        for output in outputs {
            switch output {
            case .speak(let text): sentences.append(text)
            case .offRoute: speech.feedback(.offRoute)
            case .backOnRoute: guidanceProblem = nil
            case .requestReroute: reroute(from: sample)
            case .arrived: arrive()
            }
        }
        // One utterance per reading, so two sentences from the same reading never cut each other off.
        if !sentences.isEmpty { speech.announce(sentences.joined(separator: " ")) }
    }

    private func reroute(from sample: LocationSample) {
        guard let destination else { return }
        state = state.applying(.beginReroute)
        guidanceProblem = nil
        rerouteTask?.cancel()
        let requestID = routeRequestID
        rerouteTask = Task { [weak self] in
            guard let self else { return }
            do {
                let newRoute = try await self.routeService.walkingRoute(from: sample.coordinate, to: destination)
                guard self.routeRequestID == requestID, !Task.isCancelled, var current = self.engine else { return }
                current.applyReroute(newRoute)
                let announcement = current.rerouteAnnouncement()
                self.engine = current
                self.route = newRoute
                self.progress = current.progress
                self.simulatedDistance = 0
                self.state = self.state.applying(.rerouteFinished)
                self.speech.stop()
                self.speech.announce(announcement)
            } catch {
                guard self.routeRequestID == requestID, !Task.isCancelled, var current = self.engine else { return }
                current.rerouteFailed()
                self.engine = current
                let reason = (error as? LocalizedError)?.errorDescription ?? "The route could not be recalculated."
                self.guidanceProblem = "Couldn't recalculate. \(reason)"
                self.state = self.state.applying(.rerouteFinished)
                self.speech.announce("Unable to recalculate the route.")
            }
        }
    }

    private func arrive() {
        state = state.applying(.arrive)
        stopSimulation()
        rerouteTask?.cancel()
        speech.feedback(.arrived)
        location.setMode(.browsing)  // Stop high-accuracy tracking; the journey is complete.
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: Simulated walk (testing tool)

    private static let simulatedPace = 1.4  // m/s, an ordinary walking pace.

    private func startSimulation() {
        stopSimulation()
        simulatedDistance = 0
        location.setMode(.browsing)
        simulationTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.stepSimulation()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    /// Moves the simulated walker along the current route and feeds a reading to the engine.
    private func stepSimulation() {
        guard state.isGuiding, let route = engine?.route else { return }
        guard let coordinate = MapGeometry.coordinate(at: simulatedDistance, on: route.coordinates) else { return }
        let sample = LocationSample(coordinate: coordinate, horizontalAccuracy: 5, timestamp: Date())
        process(sample, now: sample.timestamp)
        simulatedDistance = min(route.distance + 5, simulatedDistance + Self.simulatedPace * simulationSpeed)
    }

    private func stopSimulation() {
        simulationTask?.cancel()
        simulationTask = nil
    }
}
