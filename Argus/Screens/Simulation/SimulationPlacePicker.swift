import MapKit
import SwiftUI

struct SimulationPlacePicker: View {
    let title: String
    let center: CLLocationCoordinate2D
    let choose: (NavigationDestination) -> Void
    @StateObject private var search = DestinationSearchService()
    @State private var pinMode = false
    @State private var camera: MapCameraPosition = .automatic
    @State private var pin: CLLocationCoordinate2D?
    @State private var resolving = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if pinMode {
                    Map(position: $camera)
                        .onMapCameraChange { pin = $0.region.center }
                        .overlay {
                            Image(systemName: "mappin.circle.fill").font(.largeTitle)
                                .foregroundStyle(.white, AppColors.ink).offset(y: -17)
                                .allowsHitTesting(false)
                        }
                        .safeAreaInset(edge: .bottom) {
                            PrimaryButton(title: "Use this pin", icon: "mappin") {
                                guard let pin else { return }
                                let label = String(format: "%.5f, %.5f", pin.latitude, pin.longitude)
                                choose(
                                    NavigationDestination(
                                        id: label, name: label, subtitle: nil,
                                        coordinate: MapCoordinate(pin), source: .map))
                                dismiss()
                            }.disabled(pin == nil).padding()
                        }
                } else {
                    results
                        .searchable(text: $search.query, prompt: "Place or address")
                        .onSubmit(of: .search) { Task { await search.submit() } }
                        .onChange(of: search.query) { problem = nil }
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(pinMode ? "Search" : "Map") { pinMode.toggle() }.disabled(resolving)
                }
            }
        }
        .onDisappear { resolution?.cancel() }
        .onAppear {
            search.updateRegion(center: center)
            camera = .region(MKCoordinateRegion(center: center, latitudinalMeters: 800, longitudinalMeters: 800))
        }
    }

    private var results: some View {
        List {
            if resolving || search.isLoading { ProgressView() }
            if let message = problem ?? search.message { Text(message).font(.poppins(.callout)) }
            if search.query.isEmpty {
                Button {
                    pinMode = true
                } label: {
                    Label("Choose on map", systemImage: "mappin.and.ellipse")
                }
                Section("Tennessee State University") {
                    ForEach(CampusPlace.places) { place in
                        Button {
                            select(
                                SearchResult(
                                    id: place.id, title: place.name,
                                    subtitle: place.detail, kind: .campus(place)))
                        } label: {
                            Label(place.name, systemImage: place.icon)
                        }
                    }
                }
            } else {
                ForEach(search.results) { result in
                    Button {
                        select(result)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(result.title).font(.poppins(.headline))
                            Text(result.subtitle).font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                        }.multilineTextAlignment(.leading)
                    }
                }
            }
        }.detailCanvas().disabled(resolving)
    }

    @State private var resolution: Task<Void, Never>?

    private func select(_ result: SearchResult) {
        resolving = true
        resolution = Task {
            defer { resolving = false }
            do {
                let destination = try await search.resolve(result)
                guard !Task.isCancelled else { return }
                choose(destination)
                dismiss()
            } catch { problem = "Couldn’t locate this result. Try another or choose on the map." }
        }
    }
}
