// DestinationSearchService.swift
//
// Finds destinations with Apple's MapKit search. Two MapKit tools work together:
//
//   • `MKLocalSearchCompleter` gives instant suggestions while the user types ("Tennessee State Univ…").
//     It is cheap and does not return coordinates; each suggestion is just text.
//   • `MKLocalSearch` turns a chosen suggestion (or a submitted query) into real places with
//     coordinates and addresses (`MKMapItem`).
//
// Both are biased toward a region around the user (or TSU when the location is unknown), so nearby
// results rank first while destinations elsewhere remain searchable. Argus's built-in campus places are
// added at the top when their names match, as supplementary results.
//
// Searches can finish out of order when the user types quickly. Suggestions are only accepted when they
// belong to the text currently in the field, and each full search carries a generation number so an
// older, slower search can never overwrite newer results.

import Combine
import MapKit

/// One row in the search results list.
struct SearchResult: Identifiable {
    enum Kind {
        case campus(CampusPlace)
        case completion(MKLocalSearchCompletion)
        case mapItem(MKMapItem)
    }
    let id: String
    let title: String
    let subtitle: String
    let kind: Kind
}

final class DestinationSearchService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    /// Text in the search field. Every change asks the completer for fresh suggestions.
    @Published var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    @Published private(set) var results: [SearchResult] = []
    @Published private(set) var isLoading = false
    /// Empty-result or failure explanation for the results list.
    @Published private(set) var message: String?

    /// Tennessee State University's main campus: the default search region and map centre.
    static let defaultCenter = CLLocationCoordinate2D(latitude: 36.1676, longitude: -86.8303)

    private let completer = MKLocalSearchCompleter()
    private var searchCenter = DestinationSearchService.defaultCenter
    private var activeSearch: MKLocalSearch?
    private var searchGeneration = 0

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        updateRegion(center: Self.defaultCenter)
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Re-centres search on the user's real location when it becomes known.
    func updateRegion(center: CLLocationCoordinate2D) {
        searchCenter = center
        // About 8 km across: covers campus and nearby Nashville. Results outside it are still allowed.
        completer.region = MKCoordinateRegion(center: center, latitudinalMeters: 8000, longitudinalMeters: 8000)
    }

    func clear() {
        query = ""
    }

    private func queryChanged() {
        cancelFullSearch()
        let text = trimmedQuery
        guard !text.isEmpty else {
            completer.cancel()
            results = []
            message = nil
            isLoading = false
            return
        }
        // Campus places appear immediately; MapKit suggestions follow in the delegate callback.
        results = campusMatches(for: text)
        message = nil
        isLoading = true
        completer.queryFragment = text
    }

    /// Built-in campus places whose name matches the query.
    private func campusMatches(for text: String) -> [SearchResult] {
        let words = text.lowercased()
        return CampusPlace.places.filter { place in
            place.name.lowercased().contains(words) || words.contains(place.id)
        }.map { place in
            SearchResult(id: "campus-\(place.id)", title: place.name, subtitle: "TSU campus", kind: .campus(place))
        }
    }

    // MARK: MKLocalSearchCompleterDelegate

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // Ignore suggestions for text that is no longer in the field.
        guard completer.queryFragment == trimmedQuery, !trimmedQuery.isEmpty else { return }
        let suggestions = completer.results.map { completion in
            SearchResult(
                id: "completion-\(completion.title)-\(completion.subtitle)", title: completion.title,
                subtitle: completion.subtitle, kind: .completion(completion))
        }
        results = campusMatches(for: trimmedQuery) + suggestions
        isLoading = false
        message = results.isEmpty ? "No results for “\(trimmedQuery)”." : nil
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        guard completer.queryFragment == trimmedQuery else { return }
        isLoading = false
        message = Self.describe(error, query: trimmedQuery)
    }

    // MARK: Full search and selection

    /// Runs a full search for the typed text (the keyboard's Search key). Results are sorted by distance.
    func submit() async {
        let text = trimmedQuery
        guard !text.isEmpty else { return }
        cancelFullSearch()
        searchGeneration += 1
        let generation = searchGeneration
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = completer.region
        let search = MKLocalSearch(request: request)
        activeSearch = search
        isLoading = true
        message = nil
        do {
            let response = try await search.start()
            guard generation == searchGeneration else { return }  // A newer search replaced this one.
            let origin = CLLocation(latitude: searchCenter.latitude, longitude: searchCenter.longitude)
            let items = response.mapItems.sorted {
                $0.location.distance(from: origin) < $1.location.distance(from: origin)
            }
            results =
                campusMatches(for: text)
                + items.map { item in
                    SearchResult(
                        id: "item-\(item.location.coordinate.latitude),\(item.location.coordinate.longitude)",
                        title: item.name ?? text, subtitle: Self.address(of: item) ?? "", kind: .mapItem(item))
                }
            message = results.isEmpty ? "No results for “\(text)”." : nil
        } catch {
            guard generation == searchGeneration else { return }
            message = Self.describe(error, query: text)
        }
        isLoading = false
    }

    /// Turns a result into a destination with coordinates. Suggestions need one more MapKit lookup.
    func resolve(_ result: SearchResult) async throws -> NavigationDestination {
        switch result.kind {
        case .campus(let place):
            return NavigationDestination(
                id: "campus-\(place.id)", name: place.name, subtitle: "TSU campus · building reference point",
                coordinate: MapCoordinate(latitude: place.latitude, longitude: place.longitude), source: .campus)
        case .mapItem(let item):
            return Self.destination(from: item, fallbackName: result.title)
        case .completion(let completion):
            cancelFullSearch()
            let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
            activeSearch = search
            let response = try await search.start()
            guard let item = response.mapItems.first else { throw RouteServiceError.noWalkingRoute }
            return Self.destination(from: item, fallbackName: completion.title)
        }
    }

    /// Names a point the user long-pressed on the map, using MapKit reverse geocoding.
    func destination(at coordinate: CLLocationCoordinate2D) async -> NavigationDestination {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        var name = "Dropped pin"
        var subtitle: String?
        if let request = MKReverseGeocodingRequest(location: location), let item = try? await request.mapItems.first {
            subtitle = Self.address(of: item)
            if let itemName = item.name, !itemName.isEmpty { name = itemName }
        }
        return NavigationDestination(
            id: "pin-\(coordinate.latitude),\(coordinate.longitude)", name: name,
            subtitle: subtitle ?? String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude),
            coordinate: MapCoordinate(coordinate), source: .map)
    }

    private func cancelFullSearch() {
        activeSearch?.cancel()
        activeSearch = nil
    }

    static func destination(from item: MKMapItem, fallbackName: String) -> NavigationDestination {
        let coordinate = item.location.coordinate
        return NavigationDestination(
            id: "item-\(coordinate.latitude),\(coordinate.longitude)", name: item.name ?? fallbackName,
            subtitle: address(of: item), coordinate: MapCoordinate(coordinate), source: .search)
    }

    static func address(of item: MKMapItem) -> String? {
        item.address?.shortAddress ?? item.address?.fullAddress
    }

    /// Plain-language explanation for a search failure.
    static func describe(_ error: Error, query: String) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return "Search needs an internet connection." }
        if nsError.domain == MKErrorDomain, let code = MKError.Code(rawValue: UInt(nsError.code)) {
            switch code {
            case .placemarkNotFound: return "No results for “\(query)”."
            case .loadingThrottled: return "Too many searches at once. Wait a moment and try again."
            default: break
            }
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSURLErrorDomain {
            return "Search needs an internet connection."
        }
        return "Search is unavailable right now. Try again."
    }
}
