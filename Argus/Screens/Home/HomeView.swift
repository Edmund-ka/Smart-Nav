// HomeView.swift
//
// Argus's main screen: a full-screen MapKit map with live pedestrian navigation on top of it. The view
// only arranges what to show; journey logic lives in `NavigationManager`.
//
//   idle / searching   search bar (type or speak), results list, recenter button, tab bar
//   calculatingRoute   "Finding a walking route…" with Cancel
//   failed             the reason (no route, offline, no location) with Try again
//   routePreview       the whole route on the map, distance, time, arrival time, Start / Cancel
//   navigating         large instruction banner, map following the user, time/distance left,
//                      Mute / Repeat / End
//   rerouting          the banner says "Recalculating route…" while a new route is requested
//   arrived            arrival card; Done clears everything for the next journey
//
// Location runs only while Home is visible: browsing accuracy normally, navigation accuracy while
// guiding (set by NavigationManager), and off when another tab or the background is showing.

import MapKit
import SwiftUI

struct HomeView: View {
    @Binding var selectedTab: AppTab
    // `@StateObject` creates the manager once; its LocationManager is created with it, so Home owns
    // exactly one Core Location manager.
    @StateObject private var navigation = NavigationManager()
    @StateObject private var search = DestinationSearchService()
    @StateObject private var voice = VoiceDestinationInput()

    var body: some View {
        HomeContent(
            selectedTab: $selectedTab, navigation: navigation, location: navigation.location,
            speech: navigation.speech, search: search, voice: voice)
    }
}

/// Observes the managers directly so every published change redraws the screen.
private struct HomeContent: View {
    @Binding var selectedTab: AppTab
    @ObservedObject var navigation: NavigationManager
    @ObservedObject var location: LocationManager
    @ObservedObject var speech: SpeechManager
    @ObservedObject var search: DestinationSearchService
    @ObservedObject var voice: VoiceDestinationInput

    /// Starts on TSU; moves to the user once the iPhone reports a real fix.
    @State private var camera: MapCameraPosition = .region(NavigationMapView.campusRegion)
    @FocusState private var searchFocused: Bool
    @State private var topHeight: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    @State private var notice: String?
    @State private var hasCenteredOnUser = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("profileName") private var profileName = ""

    private var state: NavigationState { navigation.state }
    private var showingResults: Bool { searchFocused || !search.query.isEmpty }

    var body: some View {
        NavigationMapView(navigation: navigation, camera: $camera, onLongPress: chooseMapPoint)
            .safeAreaPadding(.top, topHeight)
            .safeAreaPadding(.bottom, bottomHeight)
            .ignoresSafeArea(.keyboard)
            .overlay(alignment: .top) {
                topArea
                    .padding(.horizontal, 14).padding(.top, 6)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        topHeight = $0
                    }
            }
            .overlay(alignment: .bottom) {
                bottomArea
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        bottomHeight = $0
                    }
            }
            .overlay(alignment: .bottomTrailing) {
                if !showingResults { recenterButton.padding(.trailing, 14).padding(.bottom, bottomHeight + 12) }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: state)
            .onAppear {
                voice.onResult = handleVoice
                location.requestPermissionIfNeeded()
                if selectedTab == .home && !state.isGuiding { location.setMode(.browsing) }
            }
            .onChange(of: selectedTab) {
                guard !state.isGuiding else { return }
                if selectedTab == .home {
                    location.setMode(.browsing)
                } else {
                    location.setMode(.off)
                    voice.cancel()
                }
            }
            .onChange(of: scenePhase) {
                if scenePhase != .active { voice.cancel() }
                guard !state.isGuiding else { return }
                location.setMode(scenePhase == .active && selectedTab == .home ? .browsing : .off)
            }
            // `onReceive` also delivers the value present when the view subscribes, so a fix that arrived
            // during launch still centres the map.
            .onReceive(location.$latestSample) { sample in
                if let coordinate = sample?.coordinate {
                    search.updateRegion(center: coordinate.clCoordinate)
                    // MapKit does not leave the fallback region by itself when the first fix arrives.
                    if !hasCenteredOnUser, state == .idle, !camera.positionedByUser {
                        hasCenteredOnUser = true
                        // A short delay lets the map finish its first layout, which would otherwise
                        // replace a camera change made in the same moment.
                        Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            if state == .idle, !camera.positionedByUser {
                                setCamera(.region(Self.region(around: coordinate)))
                            }
                        }
                    }
                }
            }
            .onChange(of: navigation.progress) { followWalker() }
            .onChange(of: state) { oldState, newState in updateCamera(from: oldState, to: newState) }
            .onChange(of: navigation.route?.id) { if state == .routePreview { showWholeRoute() } }
            .onChange(of: searchFocused) {
                if searchFocused { navigation.beginSearch() } else if search.query.isEmpty { navigation.cancelSearch() }
            }
    }

    // MARK: Top

    @ViewBuilder private var topArea: some View {
        VStack(spacing: 10) {
            if state.isGuiding, let route = navigation.route, let progress = navigation.progress {
                InstructionBanner(
                    route: route, progress: progress, state: state,
                    destinationName: navigation.destination?.name ?? "your destination",
                    spokenInstruction: navigation.currentInstruction)
            } else if state != .arrived {
                DestinationSearchBar(search: search, voice: voice, isFocused: $searchFocused, onMicrophone: toggleVoice)
                if showingResults {
                    SearchResultsList(search: search, onSelect: choose)
                }
            }
            if !state.isGuiding { locationNotice }
            if let notice = notice ?? voice.message {
                Text(notice).font(.poppins(.caption)).padding(10)
                    .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 14)))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    /// Explains missing or approximate location, with a shortcut to Settings.
    @ViewBuilder private var locationNotice: some View {
        if location.isDenied {
            VStack(alignment: .leading, spacing: 6) {
                Label("Location access is off", systemImage: "location.slash.fill").font(
                    .poppins(.subheadline, weight: .semibold))
                Text(
                    "Argus needs your location to show where you are and to give walking directions. The map is showing Tennessee State University."
                )
                .font(.poppins(.caption))
                Button("Open Settings") { location.openSettings() }
                    .font(.poppins(.subheadline, weight: .semibold)).frame(minHeight: 44)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 18)))
        } else if location.isAuthorized && !location.hasPreciseAccuracy {
            Label(
                "Precise Location is off, so directions may be inaccurate. Turn it on in Settings.",
                systemImage: "location.circle"
            )
            .font(.poppins(.caption)).padding(10)
            .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 14)))
        } else if let problem = location.problem, location.isAuthorized {
            Label(problem, systemImage: "location.slash").font(.poppins(.caption)).padding(10)
                .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 14)))
        }
    }

    // MARK: Bottom

    @ViewBuilder private var bottomArea: some View {
        if !showingResults || state.isGuiding {
            VStack(spacing: 0) {
                Group {
                    switch state {
                    case .calculatingRoute, .failed:
                        RouteStatusCard(
                            destination: navigation.destination, state: state, onRetry: navigation.requestRoute,
                            onCancel: cancelJourney)
                    case .routePreview:
                        if let destination = navigation.destination, let route = navigation.route {
                            RoutePreviewCard(
                                destination: destination, route: route,
                                calculatedAt: navigation.routeCalculatedAt ?? Date(),
                                onStart: { navigation.startNavigation() },
                                onSimulate: { navigation.startNavigation(simulated: true) },
                                onCancel: cancelJourney)
                        }
                    case .navigating, .rerouting:
                        if let progress = navigation.progress {
                            NavigationControlBar(navigation: navigation, speech: speech, progress: progress)
                        }
                    case .arrived:
                        ArrivalCard(destination: navigation.destination, onDone: cancelJourney)
                    case .idle, .searching:
                        idleCard
                    }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
                if state == .idle || state == .searching { AppTabBar(selection: $selectedTab) }
            }
            .background {
                GlassBackground(shape: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                    .ignoresSafeArea(edges: .bottom)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var idleCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(HomeGreeting.text(at: context.date, name: profileName.isEmpty ? "Edmund" : profileName))
                    .font(.poppins(.subheadline)).foregroundStyle(AppColors.secondaryInk)
            }
            Text("Where to?").font(.poppins(.title2, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("Search above, tap the microphone, or touch and hold the map.")
                .font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recenterButton: some View {
        Button(action: recenter) {
            Image(systemName: camera.positionedByUser ? "location" : "location.fill")
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 50, height: 50)
                .background(GlassBackground(shape: Circle()))
                .overlay(Circle().strokeBorder(AppColors.ink.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Center map on my location")
    }

    // MARK: Actions

    private func choose(_ result: SearchResult) {
        searchFocused = false
        notice = nil
        Task {
            do {
                let destination = try await search.resolve(result)
                search.clear()
                navigation.select(destination)
            } catch {
                notice = DestinationSearchService.describe(error, query: result.title)
            }
        }
    }

    private func chooseMapPoint(_ coordinate: CLLocationCoordinate2D) {
        searchFocused = false
        search.clear()
        Task { navigation.select(await search.destination(at: coordinate)) }
    }

    private func cancelJourney() {
        navigation.endNavigation()
        notice = nil
    }

    private static func region(around coordinate: MapCoordinate) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate.clCoordinate, latitudinalMeters: 600, longitudinalMeters: 600)
    }

    private func recenter() {
        guard let here = location.latestSample?.coordinate ?? navigation.progress?.snappedCoordinate else {
            notice = location.isDenied ? "Location access is off." : "Your location isn't available yet."
            setCamera(.region(NavigationMapView.campusRegion))
            return
        }
        notice = nil
        if state.isGuiding {
            followWalker(force: true)
        } else {
            setCamera(.region(Self.region(around: here)))
        }
    }

    /// Moves the camera when the journey changes phase.
    private func updateCamera(from oldState: NavigationState, to newState: NavigationState) {
        switch newState {
        case .routePreview:
            showWholeRoute()
        case .navigating where !oldState.isGuiding:
            followWalker(force: true)
        case .idle:
            if let here = location.latestSample?.coordinate { setCamera(.region(Self.region(around: here))) }
        default:
            break
        }
    }

    /// Fits the whole route on screen, between the search bar and the preview card.
    private func showWholeRoute() {
        guard let route = navigation.route, route.coordinates.count > 1 else { return }
        var rect = MKMapRect.null
        // Include the walker and the destination pin as well as the line, so nothing sits off screen.
        var points = route.coordinates
        if let here = location.latestSample?.coordinate { points.append(here) }
        if let destination = navigation.destination?.coordinate { points.append(destination) }
        for point in points {
            rect = rect.union(MKMapRect(origin: MKMapPoint(point.clCoordinate), size: MKMapSize(width: 1, height: 1)))
        }
        let padding = max(rect.size.width, rect.size.height) * 0.25 + 80
        setCamera(.rect(rect.insetBy(dx: -padding, dy: -padding)))
    }

    /// The navigation camera: street level, tilted, centred on the walker and turned to face the
    /// direction of travel. It is moved on every reading rather than using MapKit's own tracking mode,
    /// which resets the zoom to city level. Heading comes from the compass when available, otherwise
    /// from the direction of the route at the walker's position (north-up only when neither is known).
    private func followWalker(force: Bool = false) {
        guard state.isGuiding else { return }
        // Respect a user who panned or zoomed away, unless they pressed recenter.
        if !force, camera.positionedByUser { return }
        let routePosition = navigation.progress?.snappedCoordinate
        let gps = navigation.isSimulating ? nil : location.latestSample?.coordinate
        guard let center = gps ?? routePosition ?? navigation.route?.coordinates.first else { return }
        let routeHeading = navigation.route.map {
            MapGeometry.bearing(at: navigation.progress?.distanceTraveled ?? 0, on: $0.coordinates)
        }
        let heading = (navigation.isSimulating ? nil : location.heading) ?? routeHeading ?? 0
        let target = MapCameraPosition.camera(
            MapCamera(centerCoordinate: center.clCoordinate, distance: 350, heading: heading, pitch: 45))
        if reduceMotion {
            camera = target
        } else {
            withAnimation(.linear(duration: force ? 0.6 : 0.9)) { camera = target }
        }
    }

    private func setCamera(_ position: MapCameraPosition) {
        if reduceMotion {
            camera = position
        } else {
            withAnimation(.easeInOut(duration: 0.8)) { camera = position }
        }
    }

    // MARK: Voice

    private func toggleVoice() {
        if voice.listening {
            voice.finish()
        } else if !voice.preparing {
            searchFocused = false
            navigation.speech.stop()
            Task { await voice.start() }
        }
    }

    /// A recognized campus place is chosen directly; anything else becomes the search text.
    private func handleVoice(_ transcript: String) {
        if case .success(let request) = VoiceDestinationParser.parse(transcript) {
            let place = request.destination
            navigation.select(
                NavigationDestination(
                    id: "campus-\(place.id)", name: place.name, subtitle: "TSU campus · building reference point",
                    coordinate: MapCoordinate(latitude: place.latitude, longitude: place.longitude), source: .campus))
            return
        }
        search.query = Self.spokenQuery(transcript)
        Task { await search.submit() }
    }

    /// Removes spoken lead-ins such as "take me to" so the rest can be searched.
    static func spokenQuery(_ transcript: String) -> String {
        var text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["take me to", "navigate to", "directions to", "go to", "walk to", "find"] {
            if text.lowercased().hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        return text
    }
}
