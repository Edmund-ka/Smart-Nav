// RouteService.swift
//
// Requests walking routes. `RouteProviding` is the small contract the rest of the app depends on:
// "give me a walking route from here to there". `MapKitRouteService` fulfils it with Apple's
// `MKDirections` using the `.walking` transport type, then converts the resulting `MKRoute` into the
// app's `NavigationRoute` (polyline coordinates, distance, time and steps).
//
// Because navigation only sees `RouteProviding`, a later phase can add an accessibility-aware provider
// (for example one that avoids stairs using a campus graph) without changing the navigation engine or
// screens. Argus never substitutes a straight line when MapKit cannot find a walking route; it reports
// the problem instead.

import MapKit

/// The contract for any walking-route source.
protocol RouteProviding {
    func walkingRoute(from origin: MapCoordinate, to destination: NavigationDestination) async throws
        -> NavigationRoute
}

/// Why a route could not be produced, worded for the walker.
enum RouteServiceError: LocalizedError, Equatable {
    case noWalkingRoute
    case offline
    case serviceUnavailable
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noWalkingRoute: "No walking route was found to this destination."
        case .offline: "Routes need an internet connection. Check your connection and try again."
        case .serviceUnavailable: "Apple's routing service did not respond. Try again in a moment."
        case .cancelled: "The route request was cancelled."
        }
    }
}

struct MapKitRouteService: RouteProviding {
    func walkingRoute(from origin: MapCoordinate, to destination: NavigationDestination) async throws
        -> NavigationRoute
    {
        let request = MKDirections.Request()
        request.source = MKMapItem(
            location: CLLocation(latitude: origin.latitude, longitude: origin.longitude), address: nil)
        let end = MKMapItem(
            location: CLLocation(
                latitude: destination.coordinate.latitude, longitude: destination.coordinate.longitude),
            address: nil)
        end.name = destination.name
        request.destination = end
        request.transportType = .walking
        request.requestsAlternateRoutes = false

        let directions = MKDirections(request: request)
        do {
            // If the surrounding task is cancelled (the destination changed), cancel the network request too.
            let response = try await withTaskCancellationHandler {
                try await directions.calculate()
            } onCancel: {
                directions.cancel()
            }
            try Task.checkCancellation()
            guard let route = response.routes.first, route.polyline.pointCount >= 2 else {
                throw RouteServiceError.noWalkingRoute
            }
            return Self.convert(route)
        } catch let error as RouteServiceError {
            throw error
        } catch is CancellationError {
            throw RouteServiceError.cancelled
        } catch {
            throw Self.describe(error)
        }
    }

    /// Converts MapKit's route into the provider-independent model.
    static func convert(_ route: MKRoute) -> NavigationRoute {
        let coordinates = route.polyline.coordinateList.map { MapCoordinate($0) }
        let steps = route.steps.map { step in
            NavigationRoute.StepInput(
                instruction: step.instructions,
                distance: step.distance,
                startCoordinate: step.polyline.coordinateList.first.map { MapCoordinate($0) })
        }
        // Notices such as stairs or restricted paths, when MapKit provides them.
        let advisories = route.advisoryNotices + route.steps.compactMap(\.notice)
        return NavigationRoute(
            coordinates: coordinates, expectedTravelTime: route.expectedTravelTime, steps: steps,
            advisories: Array(Set(advisories)).sorted())
    }

    /// Maps MapKit and network errors to the user-facing cases above.
    static func describe(_ error: Error) -> RouteServiceError {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return .offline }
        if nsError.domain == MKErrorDomain, let code = MKError.Code(rawValue: UInt(nsError.code)) {
            switch code {
            case .directionsNotFound: return .noWalkingRoute
            case .serverFailure, .loadingThrottled: return .serviceUnavailable
            default: break
            }
        }
        // MapKit wraps offline failures in its own domain; the underlying error says so.
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSURLErrorDomain {
            return .offline
        }
        return .serviceUnavailable
    }
}

extension MKMultiPoint {
    /// The polyline's points as Core Location coordinates.
    var coordinateList: [CLLocationCoordinate2D] {
        var result = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&result, range: NSRange(location: 0, length: pointCount))
        return result
    }
}
