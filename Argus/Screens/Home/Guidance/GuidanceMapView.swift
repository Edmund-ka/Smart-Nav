// GuidanceMapView.swift
//
// This file draws the map on the Home screen using SwiftUI's MapKit `Map` view. It works in two modes.
// Before guidance, it shows an overview of the campus or of the planned route, with the route drawn in
// pink on a white outline (animated drawing in), a start marker, small turn markers, and a pulsing
// destination pin. During guidance, the camera becomes a tilted, heading-up "follow camera" that stays
// just ahead of the walker and rotates with the path, like a car navigation app. The part of the route
// already walked is drawn grey and the part ahead stays pink. The walker's position marker (the
// "puck") glides along the route using the smoothed progress from `GuidanceDisplay` when the position
// is matched to the route, or is drawn where GPS reports it when it is not. Staged obstacles appear as
// orange markers that fade once passed. Private marker views at the bottom of the file draw each icon.

import MapKit
import SwiftUI

/// The Home map. Previews a planned route with a draw-in animation, then becomes a tilted,
/// heading-up follow camera with a gliding position marker during guidance.
struct GuidanceMapView: View {
    let route: PlannedRoute?
    let destination: CampusPlace?
    let origin: CLLocationCoordinate2D?
    let session: NavigationSession?
    let display: GuidanceDisplay
    // Space hidden behind the top banner and bottom card, so the map centres in the visible area.
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0

    // Default view: a 780 m square around the TSU campus.
    private static let campus = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 36.1670, longitude: -86.8290),
        latitudinalMeters: 780, longitudinalMeters: 780
    )
    // Camera state belongs to the map so unrelated UI updates do not reset a user pan.
    @State private var camera: MapCameraPosition = .region(campus)
    @State private var following = false  // True once the follow camera has taken over.

    private var guiding: Bool { session != nil }
    // The path to draw: the active session's route (it may have been rerouted), else the preview route.
    private var path: [MapCoordinate] { session?.route.coordinates ?? route?.coordinates ?? [] }
    // Only turn instructions get map markers.
    private var turns: [RouteInstruction] {
        let all = session?.instructions ?? route.map { RouteInstructions.make(for: $0) } ?? []
        return all.filter { $0.kind == .turnLeft || $0.kind == .turnRight }
    }

    var body: some View {
        // During guidance only zooming is allowed, so the walker cannot accidentally pan the follow camera away.
        Map(position: $camera, interactionModes: guiding ? [.zoom] : .all) {
            routeLines
            // `Annotation` places a SwiftUI view at a map coordinate.
            ForEach(turns, id: \.id) { turn in
                if let point = MapGeometry.coordinate(at: turn.meters, on: path) {
                    Annotation("Turn", coordinate: point.clCoordinate, anchor: .center) {
                        TurnMarker(left: turn.kind == .turnLeft)
                    }.annotationTitles(.hidden)
                }
            }
            ForEach(session?.obstacles ?? []) { obstacle in
                if let point = MapGeometry.coordinate(at: obstacle.meters, on: path) {
                    Annotation(obstacle.title, coordinate: point.clCoordinate, anchor: .center) {
                        ObstacleMarker(icon: obstacle.icon, passed: display.progress > obstacle.meters + 3)
                    }.annotationTitles(.hidden)
                }
            }
            if let origin, !guiding {
                Annotation("Start", coordinate: origin, anchor: .center) { StartMarker() }
                    .annotationTitles(.hidden)
            }
            // The destination pin sits at the route's end (the mapped entrance) when there is a route.
            if let end = destination?.coordinate ?? path.last?.clCoordinate {
                Annotation(
                    destination?.name ?? "Destination", coordinate: path.last?.clCoordinate ?? end, anchor: .bottom
                ) {
                    PlacePin(icon: destination?.icon ?? "mappin", pulsing: true)
                }
            }
            if let session, let puck = puckCoordinate(session) {
                Annotation("Your position", coordinate: puck.clCoordinate, anchor: .center) {
                    UserPuck(
                        matched: session.status == .following || session.status == .arrived,
                        tint: puckTint(session))
                }.annotationTitles(.hidden)
            }
        }
        // Muted, flat map with no points of interest so the route stands out.
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .safeAreaPadding(.top, topInset)
        .safeAreaPadding(.bottom, bottomInset)
        .onChange(of: route?.id) { showOverview(animated: true) }  // Zoom to fit a new route.
        .onChange(of: guiding) {
            if guiding {
                // Fly into the follow camera over 1.4 s, then let progress updates drive it frame by frame.
                following = false
                withAnimation(.easeInOut(duration: 1.4)) { camera = followCamera() }
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    if session != nil { following = true }
                }
            } else {
                following = false
                showOverview(animated: true)
            }
        }
        // Each animation frame of progress or heading moves the follow camera.
        .onChange(of: display.progress) { if following { camera = followCamera() } }
        .onChange(of: display.heading) { if following { camera = followCamera() } }
        .accessibilityLabel(guiding ? "Guidance map" : "Campus map")
    }

    // Draws the route lines. `@MapContentBuilder` lets this property return several map items.
    @MapContentBuilder private var routeLines: some MapContent {
        let total = MapGeometry.length(path)
        let line = StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)
        // A wider white line drawn underneath gives the pink line an outline ("casing").
        let casing = StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round)
        if guiding {
            // Split the route at the walker's progress: grey behind, pink ahead.
            let travelled = MapGeometry.slice(path, from: 0, to: display.progress)
            let ahead = MapGeometry.slice(path, from: display.progress, to: total)
            if travelled.count > 1 {
                MapPolyline(coordinates: travelled.map(\.clCoordinate))
                    .stroke(Color.gray.opacity(0.55), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .mapOverlayLevel(level: .aboveLabels)
            }
            if ahead.count > 1 {
                MapPolyline(coordinates: ahead.map(\.clCoordinate)).stroke(.white, style: casing)
                    .mapOverlayLevel(level: .aboveLabels)
                MapPolyline(coordinates: ahead.map(\.clCoordinate)).stroke(AppColors.accent, style: line)
                    .mapOverlayLevel(level: .aboveLabels)
            }
        } else if path.count > 1 {
            // Preview: draw only the first `reveal` fraction of the route, producing the draw-in animation.
            let drawn = MapGeometry.slice(path, from: 0, to: max(0.5, total * display.reveal))
            if drawn.count > 1 {
                MapPolyline(coordinates: drawn.map(\.clCoordinate)).stroke(.white, style: casing)
                    .mapOverlayLevel(level: .aboveLabels)
                MapPolyline(coordinates: drawn.map(\.clCoordinate)).stroke(AppColors.accent, style: line)
                    .mapOverlayLevel(level: .aboveLabels)
            }
        }
    }

    /// Matched positions glide along the route; unmatched fixes are shown where GPS reports them.
    private func puckCoordinate(_ session: NavigationSession) -> MapCoordinate? {
        switch session.status {
        case .following, .arrived, .stopped:
            // Before the first progress estimate, fall back to the raw GPS position.
            return session.lastProgressTime == nil
                ? session.position?.coordinate : MapGeometry.coordinate(at: display.progress, on: path)
        default:
            return session.position?.coordinate
        }
    }

    // Orange when off route or uncertain, blue otherwise.
    private func puckTint(_ session: NavigationSession) -> Color {
        switch session.status {
        case .offRoute, .uncertain: return .orange
        default: return Color(red: 0.16, green: 0.45, blue: 0.95)
        }
    }

    // A 3D camera 250 m away, tilted 40°, rotated to the path heading, centred 14 m ahead of the walker
    // so more of the upcoming route is visible.
    private func followCamera() -> MapCameraPosition {
        let center = MapGeometry.coordinate(at: display.progress + 14, on: path) ?? path.first
        return .camera(
            MapCamera(
                centerCoordinate: (center ?? MapCoordinate(latitude: 36.167, longitude: -86.829)).clCoordinate,
                distance: 250, heading: display.heading, pitch: 40))
    }

    // Zooms out to fit the whole route (with padding), or to the campus if there is no route.
    private func showOverview(animated: Bool) {
        let target: MapCameraPosition
        if path.count > 1 {
            // Build the bounding box of the route by unioning a tiny rectangle at every point.
            var rect = MKMapRect.null
            for point in path {
                rect = rect.union(
                    MKMapRect(origin: MKMapPoint(point.clCoordinate), size: MKMapSize(width: 1, height: 1)))
            }
            let pad = max(rect.size.width, rect.size.height) * 0.35 + 60
            // A negative inset grows the rectangle outward by `pad` on every side.
            target = .rect(rect.insetBy(dx: -pad, dy: -pad))
        } else {
            target = .region(Self.campus)
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.9)) { camera = target }
        } else {
            camera = target
        }
    }
}

/// Position marker with a soft pulse; a matched position is solid, an unmatched one is hollow.
private struct UserPuck: View {
    var matched: Bool
    var tint: Color
    @State private var pulse = false
    var body: some View {
        ZStack {
            // Expanding, fading halo.
            Circle().fill(tint.opacity(0.25)).frame(width: 74, height: 74)
                .scaleEffect(pulse ? 1 : 0.45).opacity(pulse ? 0 : 0.9)
            Circle().fill(.white).frame(width: 36, height: 36).shadow(color: .black.opacity(0.25), radius: 5, y: 2)
            Circle().fill(matched ? tint : tint.opacity(0.55)).frame(width: 28, height: 28)
            Image(systemName: "location.north.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityHidden(true)
    }
}

// Dark circle with a walking figure, marking the route start.
private struct StartMarker: View {
    var body: some View {
        Image(systemName: "figure.walk").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            .frame(width: 30, height: 30).background(AppColors.ink, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 3)).shadow(radius: 3, y: 1)
            .accessibilityHidden(true)
    }
}

// Small white circle with a left or right turn arrow.
private struct TurnMarker: View {
    var left: Bool
    var body: some View {
        Image(systemName: left ? "arrow.turn.up.left" : "arrow.turn.up.right")
            .font(.system(size: 11, weight: .heavy)).foregroundStyle(AppColors.ink)
            .frame(width: 24, height: 24).background(.white, in: Circle())
            .overlay(Circle().stroke(AppColors.ink, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// A staged obstacle on the simulated walk; it fades once the walker has passed it.
private struct ObstacleMarker: View {
    var icon: String
    var passed: Bool
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
            .frame(width: 28, height: 28).background(GuidanceStep.warning, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2.5)).shadow(radius: 3, y: 1)
            .opacity(passed ? 0.35 : 1)
            .animation(.easeOut(duration: 0.4), value: passed)
            .accessibilityHidden(true)
    }
}
