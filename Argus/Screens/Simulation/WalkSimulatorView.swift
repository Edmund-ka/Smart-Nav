import MapKit
import SwiftUI

struct WalkSimulatorView: View {
    let isTabSelected: Bool
    private enum Sheet: String, Identifiable {
        case origin = "Starting point"
        case destination = "Destination"
        case log = "Walk log"
        var id: Self { self }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scene
    @State private var origin: NavigationDestination?
    @State private var destination: NavigationDestination?
    @State private var sheet: Sheet?
    @State private var demo = false
    @State private var original: NavigationRoute?
    @State private var walk: SimulatedWalk?
    @State private var playing = false
    @State private var speed = 4
    @State private var request: Task<Void, Never>?
    @State private var problem: String?
    @State private var camera = MapCameraPosition.region(NavigationMapView.campusRegion)
    @StateObject private var speech = SpeechManager()

    private var active: Bool { isTabSelected && scene == .active && !demo }
    private var ticking: Bool { playing && active && request == nil }

    var body: some View {
        VStack(spacing: 0) {
            routeMap
            ScrollView {
                VStack(alignment: .leading, spacing: walk == nil ? 14 : 9) {
                    if let walk { player(walk) } else { planner }
                }.padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 410)
            .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
        }
        .background(AppColors.mist.ignoresSafeArea())
        .sheet(item: $sheet) { choice in
            if choice == .log {
                history
            } else {
                SimulationPlacePicker(
                    title: choice.rawValue,
                    center: (choice == .origin ? origin ?? destination : destination ?? origin)?.coordinate.clCoordinate
                        ?? DestinationSearchService.defaultCenter
                ) { place in
                    if choice == .origin { origin = place } else { destination = place }
                    problem = nil
                    camera = .automatic
                }
            }
        }
        .fullScreenCover(isPresented: $demo) {
            SimulationView(isTabSelected: isTabSelected)
                .safeAreaInset(edge: .bottom) {
                    Button("Back to route builder") { demo = false }
                        .frame(maxWidth: .infinity, minHeight: 48).background(.white)
                }
                .font(.poppins(.body)).foregroundStyle(AppColors.ink).preferredColorScheme(.light)
        }
        #if DEBUG
            .onAppear {
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--run-demo") || arguments.contains("--preview-evaluation") {
                    demo = true
                } else if arguments.contains("--test-walk"), origin == nil {
                    func endpoint(_ place: CampusPlace) -> NavigationDestination {
                        NavigationDestination(
                            id: place.id, name: place.name, subtitle: nil,
                            coordinate: MapCoordinate(place.coordinate), source: .campus)
                    }
                    origin = CampusPlace.places.first { $0.id == "boyd" }.map(endpoint)
                    destination = CampusPlace.places.first { $0.id == "library" }.map(endpoint)
                    calculate()
                }
            }
        #endif
        .task(id: ticking) {
            while ticking {
                do { try await Task.sleep(for: .milliseconds(1000 / speed)) } catch { return }
                guard ticking, !Task.isCancelled else { return }
                tick()
            }
        }
        .onChange(of: active) { if !active { pause() } }
        .onDisappear { pause() }
    }

    private var routeMap: some View {
        Map(position: $camera) {
            if let walk {
                let line = walk.engine.route.coordinates.map(\.clCoordinate)
                MapPolyline(coordinates: line).stroke(.white, lineWidth: 11)
                MapPolyline(coordinates: line).stroke(AppColors.accent, lineWidth: 7)
                if let end = walk.engine.route.coordinates.last, walk.endpointGap > 12 {
                    Marker("Route end", systemImage: "flag.checkered", coordinate: end.clCoordinate)
                        .tint(AppColors.ink)
                }
                if walk.incident == .drift, let fix = walk.fix, fix.horizontalAccuracy > 50 {
                    Annotation("GPS fix", coordinate: fix.coordinate.clCoordinate) {
                        Image(systemName: "scope").font(.title).foregroundStyle(.orange)
                    }
                }
                Annotation("Walker", coordinate: walk.position.clCoordinate) {
                    Image(systemName: "figure.walk").font(.headline).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(AppColors.ink, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }.annotationTitles(.hidden)
            }
            if let origin, walk == nil {
                Marker(origin.name, systemImage: "figure.walk", coordinate: origin.coordinate.clCoordinate)
                    .tint(AppColors.ink)
            }
            if let destination {
                Marker(destination.name, systemImage: "mappin", coordinate: destination.coordinate.clCoordinate)
                    .tint(AppColors.accent)
            }
        }
        .mapStyle(.standard(emphasis: .muted))
        .mapControlVisibility(.hidden)
        .safeAreaInset(edge: .top) {
            HStack {
                Chip(text: "Simulation", symbol: "figure.walk.motion").background(.white, in: Capsule())
                Spacer()
                if let walk {
                    Button {
                        camera = .region(
                            MKCoordinateRegion(
                                center: walk.position.clCoordinate,
                                latitudinalMeters: 210, longitudinalMeters: 210))
                    } label: {
                        Image(systemName: "scope").frame(width: 44, height: 44)
                    }
                    .background(.white, in: Circle()).accessibilityLabel("Center on simulated walker")
                    Button {
                        pause()
                        sheet = .log
                    } label: {
                        Label("Log", systemImage: "list.bullet").padding(.horizontal, 14).frame(minHeight: 44)
                    }
                    .background(.white, in: Capsule())
                }
            }.padding(.horizontal, 18).padding(.top, 6)
        }
    }

    @ViewBuilder private var planner: some View {
        Text("Simulate a walk").font(.poppins(.title2, weight: .bold))
        HStack {
            VStack(spacing: 4) {
                endpoint(.origin, origin)
                Divider()
                endpoint(.destination, destination)
            }
            Button {
                (origin, destination) = (destination, origin)
                problem = nil
            } label: {
                Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
            }
            .background(.white, in: Circle()).accessibilityLabel("Swap start and destination")
        }.padding(12).background(AppColors.mist.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
            .disabled(request != nil)
        if let problem { Text(problem).font(.poppins(.footnote)) }
        if request != nil {
            HStack {
                ProgressView("Finding a walking route…")
                Spacer()
                Button("Cancel") { edit() }
            }
        } else {
            PrimaryButton(title: "Preview route", icon: "map.fill") { calculate() }
                .disabled(origin == nil || destination == nil)
                .opacity(origin == nil || destination == nil ? 0.5 : 1)
            Button {
                demo = true
            } label: {
                Label("Boyd Hall → Library demo", systemImage: "play.circle.fill")
                    .font(.poppins(.subheadline, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private func endpoint(_ choice: Sheet, _ place: NavigationDestination?) -> some View {
        Button {
            sheet = choice
        } label: {
            HStack {
                Image(systemName: choice == .origin ? "circle.circle" : "flag.fill").frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.rawValue).font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                    Text(place?.name ?? "Search or drop a pin").font(.poppins(.subheadline, weight: .semibold))
                        .multilineTextAlignment(.leading)
                }
                Spacer()
            }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func player(_ current: SimulatedWalk) -> some View {
        HStack {
            Text(current.engine.destination.name).font(.poppins(.headline, weight: .bold)).lineLimit(2)
            Spacer()
            Button("Edit route") { edit() }.font(.poppins(.footnote, weight: .semibold)).frame(minHeight: 44)
        }
        VStack(alignment: .leading, spacing: 4) {
            Text(problem == nil ? current.status : "Reroute unavailable").font(.poppins(.caption, weight: .semibold))
                .foregroundStyle(AppColors.mist)
            Text(current.instruction).font(.poppins(.callout, weight: .semibold))
        }.foregroundStyle(.white).routePanel(inset: 14)
        let remaining = current.engine.hasArrived ? 0 : current.engine.progress.distanceRemaining
        ProgressView(value: current.engine.route.distance - remaining, total: current.engine.route.distance)
            .tint(AppColors.accent).accessibilityLabel("Current route progress")
        HStack {
            Text("\(NavigationFormat.distance(remaining)) left")
            Spacer()
            Text(Duration.seconds(current.seconds).formatted(.time(pattern: .minuteSecond)))
            Spacer()
            Text(current.reroutes == 1 ? "1 reroute" : "\(current.reroutes) reroutes")
        }.font(.poppins(.footnote)).monospacedDigit()
        if let problem {
            Text(problem).font(.poppins(.footnote))
            Button("Retry reroute") { calculate() }.frame(minHeight: 44)
        }
        HStack {
            RoundIconButton(symbol: "arrow.counterclockwise", label: "Restart original route") { restart() }
            PrimaryButton(
                title: current.engine.hasArrived || current.stalled ? "Replay" : playing ? "Pause" : "Play",
                icon: playing ? "pause.fill" : "play.fill"
            ) {
                if playing {
                    pause()
                } else {
                    if current.engine.hasArrived || current.stalled { restart() }
                    if walk?.seconds == 0, let text = walk?.start() { speech.announce(text) }
                    playing = true
                }
            }.disabled(request != nil || problem != nil).opacity(request != nil || problem != nil ? 0.45 : 1)
            RoundIconButton(
                symbol: speech.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: speech.isMuted ? "Unmute guidance" : "Mute guidance"
            ) { speech.isMuted.toggle() }
        }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Menu {
                ForEach(SimulatedWalk.Incident.allCases, id: \.self) { incident in
                    Button(incident == .miss && current.nextTurn == nil ? "No upcoming turn" : incident.rawValue) {
                        walk?.inject(incident)
                    }.disabled(incident == .miss && current.nextTurn == nil)
                }
            } label: {
                HStack {
                    Label(current.incident?.rawValue ?? "Add a scenario", systemImage: "waveform.path.ecg")
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }.font(.poppins(.subheadline, weight: .semibold)).padding(.horizontal, 14).frame(minHeight: 46)
                    .background(AppColors.mist, in: RoundedRectangle(cornerRadius: 14))
            }.disabled(current.incident != nil || current.engine.hasArrived || current.stalled)
            Picker("Playback speed", selection: $speed) {
                ForEach([1, 4, 16, 64], id: \.self) { value in Text("\(value)×").tag(value) }
            }.pickerStyle(.menu)
                .font(.poppins(.headline)).frame(minWidth: 74, minHeight: 46)
                .background(AppColors.mist.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var history: some View {
        NavigationStack {
            List {
                if let walk {
                    Section("Simulated time") {
                        ForEach(Array(walk.events.enumerated()), id: \.offset) { _, event in Text(event) }
                        if walk.events.isEmpty { Text("Press Play or add a scenario to begin.") }
                    }
                }
            }.detailCanvas().navigationTitle("Walk log").toolbar { Button("Done") { sheet = nil } }
        }
    }

    private func pause() {
        playing = false
        speech.stop()
    }

    private func edit() {
        pause()
        request?.cancel()
        request = nil
        problem = nil
        walk = nil
        original = nil
        camera = .automatic
    }

    private func restart() {
        guard let original, let destination else { return }
        pause()
        request?.cancel()
        request = nil
        problem = nil
        walk = SimulatedWalk(route: original, destination: destination)
        camera = .automatic
    }

    private func tick() {
        guard var current = walk else { return }
        let outputs = current.advance()
        walk = current
        for output in outputs {
            switch output {
            case .speak(let text): speech.announce(text)
            case .requestReroute: calculate()
            case .arrived: playing = false
            default: break
            }
        }
        if current.stalled { pause() }
    }

    private func calculate() {
        guard let start = walk?.position ?? origin?.coordinate, let destination, request == nil else { return }
        guard walk != nil || start.distance(to: destination.coordinate) > 1 else {
            problem = "Choose two different places."
            return
        }
        problem = nil
        request = Task { @MainActor in
            defer { if !Task.isCancelled { request = nil } }
            do {
                let route = try await MapKitRouteService().walkingRoute(from: start, to: destination)
                try Task.checkCancellation()
                guard route.distance > 0 else { throw RouteServiceError.noWalkingRoute }
                if var current = walk {
                    let text = current.replaceRoute(route)
                    walk = current
                    if active && playing { speech.announce(text) }
                } else {
                    original = route
                    walk = SimulatedWalk(route: route, destination: destination)
                    #if DEBUG
                        let args = ProcessInfo.processInfo.arguments
                        if args.contains("--test-departure") || args.contains("--test-miss") {
                            speed = 16
                            walk?.inject(args.contains("--test-miss") ? .miss : .depart)
                            playing = true
                        }
                    #endif
                }
                camera = .automatic
            } catch {
                guard !Task.isCancelled else { return }
                pause()
                problem = error.localizedDescription
                walk?.log("Reroute failed: \(error.localizedDescription)")
            }
        }
    }
}
