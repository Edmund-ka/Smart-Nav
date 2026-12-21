// SimulationView.swift
//
// This file is the Simulate tab, a self-running demonstration of Argus that does not need anyone to
// walk outside. It plays back a scripted walk from Boyd Hall to the library along the route in
// `SimulationRoute`. On every playback step the walker moves 0.7 metres, and its position is turned
// into a simulated GPS reading and fed into the real `NavigationSession` engine, so the turn
// announcements, off-route warnings, and arrival are produced by the same code used for live guidance.
// The user can pick one of three scenarios (follow the route, miss the first turn, or one stray GPS
// reading) to see how the engine reacts, and choose normal or 4x speed. Along the way, scripted
// accessibility checkpoints (stairs, people, uneven pavement, the door sign) pause the walker for three
// seconds while their cue is spoken. The top half shows either a map with the route, markers, and the
// moving walker, or campus photos that change with progress. The bottom half shows the current status,
// a progress bar, play/pause/restart/repeat buttons, settings, and a log of events. Playback stops
// automatically if the user switches tabs or leaves the app, and a fixed "sensor clock" is used so the
// demo produces the same results every time it runs.

import MapKit
import SwiftUI

/// Single-page presentation using scripted positions, not live GPS or obstacle detection.
struct SimulationView: View {
    // Loaded once and shared; `SimulationRoute()` returns nil if the route file is missing.
    private static let route = SimulationRoute()
    var isTabSelected: Bool
    @State private var scenario: WalkScenario
    @State private var step = 0  // Playback step; each step is 0.7 m of walking.
    @State private var session: NavigationSession?  // The real engine, fed simulated positions.
    @State private var showingEvaluation = false
    // A fixed starting time (November 2023) for the simulated sensor clock, so each run is identical.
    private let sensorStart = Date(timeIntervalSince1970: 1_700_000_000)
    @State private var showingDetails = false
    @State private var checkpoint: AccessibilityCheckpoint?  // The checkpoint currently being shown.
    @State private var visitedCheckpoints: Set<String> = []
    @State private var events: [String] = []  // Messages shown in the "Scenario results" log.
    @StateObject private var speaker = GuidanceOutput()
    @State private var playing = false
    @State private var speed = 4.0  // Playback speed multiplier (1× or 4×).
    @State private var camera: MapCameraPosition = .automatic
    @State private var showImages = false  // Map view or campus photo view.
    @State private var lastInstruction = "Alerts are scripted for this walk."
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initialScenario: WalkScenario = .normal, isTabSelected: Bool = true) {
        _scenario = State(initialValue: initialScenario)
        self.isTabSelected = isTabSelected
    }
    // Metres of route progress at the current step (for the chosen scenario).
    private var meters: Double { Self.route?.sample(step, scenario).progress ?? 0 }
    // Image changes are tied to route progress, not a separate slideshow timer.
    // The tuple returns both the image name and its spoken description.
    private var scene: (name: String, description: String) {
        let fraction = meters / max(Self.route?.length ?? 1, 1)
        if fraction < 0.08 { return ("boyd-overview", "Starting near Boyd Hall. Campus imagery, not a live camera.") }
        if fraction < 0.7 {
            return ("route-overhead", "Overhead view of the approximate path between Boyd Hall and the library.")
        }
        if fraction < 0.93 { return ("route-oblique", "Oblique campus view approaching the library area.") }
        return ("library-pin", "Library destination reference pin. The entrance is not field verified.")
    }
    var body: some View {
        Group {
            if let route = Self.route {
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        if showImages {
                            // `.equatable()` makes SwiftUI skip redrawing the photo unless its name/description change.
                            CampusPhotoView(name: scene.name, description: scene.description)
                                .equatable()
                                .frame(maxWidth: .infinity).frame(maxHeight: .infinity)
                                .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 18)))
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                            Text(scene.description).font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                        } else {
                            Map(position: $camera) {
                                // Route line: a wide white outline under a pink line.
                                MapPolyline(route.line).stroke(
                                    .white, style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
                                MapPolyline(route.line).stroke(
                                    AppColors.accent,
                                    style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                                Annotation("Boyd Hall", coordinate: route.points[0].coordinate, anchor: .bottom) {
                                    PlacePin(icon: "building.2.fill", tint: AppColors.ink)
                                }
                                Annotation("Library", coordinate: route.coordinate(at: route.length), anchor: .bottom) {
                                    PlacePin(icon: "books.vertical.fill", pulsing: !reduceMotion)
                                }
                                // A tappable marker for each checkpoint, placed by its fraction along the route.
                                ForEach(AccessibilityCheckpoint.examples) { point in
                                    Annotation(
                                        point.title, coordinate: route.coordinate(at: route.length * point.fraction),
                                        anchor: point.fraction < 0.05 || point.fraction > 0.95 ? .top : .center
                                    ) {
                                        Button {
                                            present(point)
                                        } label: {
                                            Image(systemName: point.symbol)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(AppColors.ink)
                                                .frame(width: 28, height: 28)
                                                .background(AppColors.mist, in: Circle())
                                                .overlay(Circle().stroke(AppColors.ink, lineWidth: 1.5))
                                                .frame(width: 44, height: 44)  // Larger invisible touch area.
                                                .contentShape(Rectangle())
                                        }.accessibilityLabel("\(point.title). \(point.source)")
                                    }.annotationTitles(.hidden)
                                }
                                if step > 0 {
                                    // The walker, drawn at the (possibly off-route) scripted position.
                                    Annotation(
                                        "Simulated walker", coordinate: route.sample(step, scenario).position.coordinate
                                    ) {
                                        Image(systemName: "figure.walk.circle.fill").font(.poppins(.title))
                                            .foregroundStyle(
                                                .white, AppColors.accent)
                                    }
                                }
                            }.mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                                .mapControlVisibility(.hidden)
                                .accessibilityLabel("Simulation route map. Progress and instructions are below.")
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        HStack {
                            Chip(text: "Simulation", symbol: "figure.walk.motion")
                                .background(.white, in: Capsule())
                            Spacer()
                            Button {
                                playing = false
                                speaker.stop()
                                showingDetails = true
                            } label: {
                                Image(systemName: "list.bullet")
                                    .font(.headline)
                                    .frame(width: 44, height: 44)
                                    .background(.white, in: Circle())
                            }.accessibilityLabel("Accessibility points and simulation results")
                            Button {
                                showImages.toggle()
                            } label: {
                                Label(
                                    showImages ? "Map" : "Photos", systemImage: showImages ? "map.fill" : "photo.fill"
                                )
                                .font(.poppins(.footnote, weight: .semibold))
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(.white, in: Capsule())
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 4)
                            .shadow(color: AppColors.ink.opacity(0.12), radius: 8, y: 3)
                    }
                    ScrollView { controls(route) }
                        .frame(maxHeight: 426)
                        .scrollBounceBehavior(.basedOnSize)
                        .background(
                            .white,
                            in: UnevenRoundedRectangle(
                                topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet))
                }
                .background(AppColors.mist.ignoresSafeArea())
                .onAppear {
                    // Frame the whole route with 200 map-point padding on each side.
                    camera = .rect(route.line.boundingMapRect.insetBy(dx: -200, dy: -200))
                    if session == nil { reset() }
                    #if DEBUG
                        if ProcessInfo.processInfo.arguments.contains("--run-demo") { playing = true }
                    #endif
                }
                .sheet(isPresented: $showingDetails) { details }
                .sheet(isPresented: $showingEvaluation) {
                    if let session { NavigationStack { NavigationEventsView(session: session, expected: nil) } }
                }
                // The playback loop. The task restarts whenever the id (playing AND tab visible AND app active)
                // changes, and SwiftUI cancels it automatically when that condition becomes false.
                .task(id: playing && isTabSelected && scenePhase == .active) {
                    guard playing, isTabSelected, scenePhase == .active else { return }
                    // Stop on arrival or after walking 80 m past the route length (a safety limit).
                    while playing && session?.status != .arrived && step < Int((route.length + 80) / 0.7) {
                        // 500 ms per step at 1×, 125 ms at 4×.
                        do { try await Task.sleep(for: .milliseconds(Int(500 / speed))) } catch { return }
                        step += 1
                        let sample = route.sample(step, scenario)
                        // Simulated sensor time advances 0.5 s per step regardless of playback speed, so the
                        // engine sees the same timing (about 1.4 m/s) at 1× and 4×.
                        let time = sensorStart.addingTimeInterval(Double(step) * 0.5)
                        let reading = NavigationInputs.simulated(
                            time: time,
                            coordinate: MapCoordinate(
                                latitude: sample.position.coordinate.latitude,
                                longitude: sample.position.coordinate.longitude),
                            accuracy: 1)
                        // Feed the reading into the engine and speak/log any new events.
                        let newEvents = session?.receive(reading, now: time) ?? []
                        if let last = newEvents.last {
                            lastInstruction = last.message
                            events.append(contentsOf: newEvents.map(\.message))
                            speaker.announce(newEvents)
                        }
                        // Hold the walker briefly while the short cue plays, then continue automatically.
                        // Cancellation on Pause, tab changes, or backgrounding also cancels this wait.
                        if let point = AccessibilityCheckpoint.examples.first(where: {
                            !visitedCheckpoints.contains($0.id) && meters >= route.length * $0.fraction
                        }) {
                            visitedCheckpoints.insert(point.id)
                            present(point)
                            do { try await Task.sleep(for: .seconds(3)) } catch { return }
                            checkpoint = nil
                            continue
                        }
                    }
                    playing = false
                    #if DEBUG
                        if ProcessInfo.processInfo.arguments.contains("--preview-evaluation") {
                            showingEvaluation = true
                        }
                    #endif
                    if session?.status != .arrived {
                        lastInstruction = "Playback ended without confirmed arrival. Review evaluation."
                    }
                }
                .onChange(of: isTabSelected) { if !isTabSelected { speaker.stop() } }
                .onChange(of: scenePhase) { if scenePhase != .active { speaker.stop() } }
                .onDisappear {
                    playing = false
                    speaker.stop()
                }
            } else {
                ContentUnavailableView(
                    "Route unavailable", systemImage: "map",
                    description: Text("The bundled presentation route could not be opened."))
            }
        }.navigationTitle("Campus simulation").navigationBarTitleDisplayMode(.inline)
    }
    // Hierarchy: what is happening (status), how far (progress), the one main action, then settings.
    private func controls(_ route: SimulationRoute) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Boyd Hall → Library").font(.poppins(.title2, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("\(Int(route.length)) m").font(.poppins(.subheadline, weight: .semibold))
                    .foregroundStyle(AppColors.secondaryInk)
            }
            // Status card: shows the active checkpoint if there is one, otherwise the walk status.
            HStack(alignment: .top, spacing: Spacing.m) {
                IconBadge(
                    symbol: checkpoint?.symbol ?? statusSymbol,
                    tint: checkpoint != nil ? AppColors.warning : .white.opacity(0.18), size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(checkpoint?.title ?? statusTitle).font(.poppins(.headline, weight: .semibold))
                    Text(checkpoint?.description ?? lastInstruction).font(.poppins(.callout))
                        .foregroundStyle(AppColors.mist).fixedSize(horizontal: false, vertical: true)
                    if let checkpoint {
                        Text(checkpoint.source).font(.poppins(.caption2)).foregroundStyle(AppColors.mist)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white).routePanel(inset: 15)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: checkpoint?.id)
            // Progress bar with metres walked and metres to go.
            VStack(spacing: 6) {
                ProgressView(value: meters, total: route.length).tint(AppColors.accent)
                    .accessibilityLabel("Simulated walk progress")
                HStack {
                    Text("\(Int(meters)) m walked")
                    Spacer()
                    Text("\(Int(max(0, route.length - meters))) m to go")
                }
                .font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk).monospacedDigit()
            }
            // Main controls: restart, play/pause, repeat.
            HStack(spacing: Spacing.m) {
                RoundIconButton(symbol: "arrow.counterclockwise", label: "Restart") {
                    playing = false
                    reset()
                }
                PrimaryButton(
                    title: playing ? "Pause" : session?.status == .arrived ? "Replay" : step > 0 ? "Resume" : "Play",
                    icon: playing ? "pause.fill" : "play.fill"
                ) {
                    if session?.status == .arrived { reset() }
                    checkpoint = nil
                    playing.toggle()  // Changing `playing` restarts or cancels the playback task above.
                    if playing && step == 0 { speak("Starting the simulated walk from Boyd Hall to the library.") }
                    if !playing { speaker.stop() }
                }
                RoundIconButton(symbol: "speaker.wave.2.fill", label: "Repeat instruction") { speak(lastInstruction) }
            }
            // Settings: scenario and speed. Changing the scenario stops and resets the walk.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Menu {
                    Picker("Scenario", selection: $scenario) {
                        ForEach(WalkScenario.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    settingLabel(
                        "Scenario", scenario.rawValue, "point.topleft.down.to.point.bottomright.curvepath.fill")
                }
                .onChange(of: scenario) {
                    playing = false
                    reset()
                }
                Picker("Speed", selection: $speed) {
                    Text("1×").tag(1.0)
                    Text("4×").tag(4.0)
                }
                .pickerStyle(.segmented).frame(width: 96)
                .accessibilityLabel("Playback speed")
            }
        }
        .tint(AppColors.ink)
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, Spacing.m)
    }

    private var details: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(AccessibilityCheckpoint.examples) { point in
                        Button {
                            showingDetails = false
                            present(point)
                        } label: {
                            BadgeLabel(title: point.title, symbol: point.symbol, tint: AppColors.ink)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                } header: {
                    SectionHeading(title: "Accessibility points")
                } footer: {
                    Text("Tap a point to hear its scripted cue. Locations are approximate.")
                }
                Section {
                    if events.isEmpty {
                        Text("Play the walk to see guidance events here.").font(.poppins(.subheadline))
                    } else {
                        if let session {
                            NavigationLink("Navigation evaluation") {
                                NavigationEventsView(session: session, expected: nil)
                            }
                        }
                        ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                            Text(event).font(.poppins(.subheadline))
                        }
                    }
                } header: {
                    SectionHeading(title: "Scenario results")
                }
            }
            .detailCanvas()
            .navigationTitle("Simulation details")
            .toolbar { Button("Done") { showingDetails = false } }
        }
        .presentationDetents([.medium, .large])
    }

    private var statusTitle: String {
        if session?.status == .arrived { return "Arrived at the library" }
        if playing { return "Walking the route" }
        return step == 0 ? "Simulated guidance" : "Paused"
    }
    private var statusSymbol: String {
        if session?.status == .arrived { return "flag.checkered" }
        return playing ? "figure.walk" : step == 0 ? "speaker.wave.2.fill" : "pause.fill"
    }

    // A menu label with a small title above the current value.
    private func settingLabel(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.poppins(.caption2)).foregroundStyle(AppColors.secondaryInk)
                Text(value).font(.poppins(.footnote, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(AppColors.ink)
        .padding(.horizontal, Spacing.m).frame(minHeight: 48)
        .background(
            AppColors.mist.opacity(0.65), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }

    /// Manual inspection does not mark a checkpoint visited; walking past it still triggers its cue.
    private func present(_ point: AccessibilityCheckpoint) {
        checkpoint = point
        emit(point.description)
    }

    /// Keep the displayed instruction, event history, haptic, and spoken cue in sync.
    private func emit(_ message: String) {
        lastInstruction = message
        events.append(message)
        // Record it in the session as a "demonstration" event, then announce only that new event.
        let count = session?.events.count ?? 0
        session?.demonstrate(message, at: sensorStart.addingTimeInterval(Double(step) * 0.5))
        speaker.announce(Array((session?.events ?? []).dropFirst(count)))
    }
    private func speak(_ message: String) {
        guard isTabSelected else { return }  // Never speak from a tab the user is not looking at.
        speaker.repeatMessage(message)
    }
    /// Reset both position and detector state for a repeatable presentation.
    private func reset() {
        speaker.stop()
        step = 0
        // A fresh engine session on the bundled demo map, starting at the fixed sensor time.
        session = try? ReplayInputs.demoSession(source: .simulation, started: sensorStart)
        events = []
        checkpoint = nil
        visitedCheckpoints = []
        lastInstruction = "Alerts are scripted for this walk."
    }
}
