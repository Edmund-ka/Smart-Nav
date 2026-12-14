// NavigationMapView.swift
//
// The full-screen MapKit map on Home. It shows the user's real location (MapKit's blue dot, which
// appears only once the iPhone reports a fix), the walking route, and the destination marker. The
// route is drawn in two parts during navigation: the part already walked in grey and the part ahead in
// Argus pink with a white outline. The camera position is owned by `HomeView`, which moves it for the
// route preview and for follow-the-user navigation; panning, zooming and rotating always remain
// available. A long press on the map (when not navigating) picks that point as a destination.

import MapKit
import SwiftUI

struct NavigationMapView: View {
    @ObservedObject var navigation: NavigationManager
    @Binding var camera: MapCameraPosition
    /// Called with the coordinate the user long-pressed.
    var onLongPress: (CLLocationCoordinate2D) -> Void

    /// Tennessee State University: shown when the user's location is unknown. Never used as a location.
    static let campusRegion = MKCoordinateRegion(
        center: DestinationSearchService.defaultCenter, latitudinalMeters: 900, longitudinalMeters: 900)

    var body: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: .all) {
                UserAnnotation()
                routeLines
                if let destination = navigation.destination {
                    Marker(destination.name, systemImage: "mappin", coordinate: destination.coordinate.clCoordinate)
                        .tint(AppColors.accent)
                }
                // A simulated walk has no real GPS dot, so its position is drawn explicitly.
                if navigation.isSimulating, let position = navigation.progress?.snappedCoordinate {
                    Annotation("Simulated position", coordinate: position.clCoordinate, anchor: .center) {
                        Circle().fill(.orange).frame(width: 22, height: 22)
                            .overlay(Circle().stroke(.white, lineWidth: 3)).shadow(radius: 3)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .all))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            // LongPressGesture alone does not report where the finger is, so it is followed by a
            // zero-distance drag whose location is converted to a map coordinate when the finger lifts.
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.6)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                    .onEnded { value in
                        guard !navigation.state.isGuiding, case .second(true, let drag?) = value,
                            let coordinate = proxy.convert(drag.location, from: .local)
                        else { return }
                        onLongPress(coordinate)
                    }
            )
        }
        .accessibilityLabel(navigation.state.isGuiding ? "Navigation map" : "Map")
        .accessibilityHint(navigation.state.isGuiding ? "" : "Touch and hold to choose a destination")
    }

    @MapContentBuilder private var routeLines: some MapContent {
        if let route = navigation.route, route.coordinates.count > 1 {
            let walked = navigation.state.isGuiding ? (navigation.progress?.distanceTraveled ?? 0) : 0
            let ahead = MapGeometry.slice(route.coordinates, from: walked, to: route.distance)
            let behind = MapGeometry.slice(route.coordinates, from: 0, to: walked)
            if behind.count > 1 {
                MapPolyline(coordinates: behind.map(\.clCoordinate))
                    .stroke(
                        Color.gray.opacity(0.6), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }
            let remaining = ahead.count > 1 ? ahead : route.coordinates
            MapPolyline(coordinates: remaining.map(\.clCoordinate))
                .stroke(.white, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: remaining.map(\.clCoordinate))
                .stroke(AppColors.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        }
    }
}
