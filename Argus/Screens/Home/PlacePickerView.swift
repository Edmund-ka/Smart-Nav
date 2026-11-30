// PlacePickerView.swift
//
// This file is the list screen for choosing a starting point or destination by touch, as an
// alternative to speaking. It appears as a sheet over the Home screen. It lists every destination
// available in the loaded campus map, with saved (favourite) places sorted to the top and the rest in
// alphabetical order. A search bar filters the list by name. When choosing a starting point, an extra
// "Current location" option is shown at the top. The currently selected place shows a checkmark and
// saved places show a star, each with a VoiceOver label. When the user taps a place, the view calls
// the `choose` closure supplied by Home, passing the place (or nil for current location), and closes
// itself.

import SwiftUI

/// Touch-based fallback for selecting an origin or destination without speech.
struct PlacePickerView: View {
    let choosingStart: Bool  // True when picking the starting point; false for the destination.
    let selectedID: String?
    var choose: (CampusPlace?) -> Void  // Callback to Home with the user's choice.
    @EnvironmentObject private var maps: CampusMapStore
    @Environment(\.dismiss) private var dismiss  // Calling `dismiss()` closes this sheet.
    @State private var search = ""
    @AppStorage("favoritePlaces") private var favorites = ""  // Comma-separated saved place IDs.
    // The filtered and sorted list of places.
    private var places: [CampusPlace] {
        CampusPlace.available(in: maps.graph)
            // Keep everything when the search box is empty; otherwise case-insensitive name matching.
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
            .sorted { first, second in
                // Saved places come first; within each group sort alphabetically.
                let firstSaved = SavedPlaces.contains(first.id, in: favorites)
                let secondSaved = SavedPlaces.contains(second.id, in: favorites)
                if firstSaved != secondSaved { return firstSaved }
                return first.name < second.name
            }
    }
    var body: some View {
        NavigationStack {
            List {
                Group {
                    if choosingStart {
                        Button {
                            choose(nil)  // nil means "use my current location".
                            dismiss()
                        } label: {
                            Label("Current location", systemImage: "location.fill")
                        }
                    }
                    Section(choosingStart ? "Campus starting points" : "Campus destinations") {
                        ForEach(places) { place in
                            Button {
                                choose(place)
                                dismiss()
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: place.icon).font(.poppins(.title2)).frame(width: 36)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(place.name).font(.poppins(.headline))
                                        Text(place.detail).font(.poppins(.caption)).foregroundStyle(
                                            AppColors.secondaryInk)
                                    }
                                    Spacer()
                                    // Checkmark for the current choice; otherwise a star if it is saved.
                                    if selectedID == place.id {
                                        Image(systemName: "checkmark").accessibilityLabel("Selected")
                                    } else if SavedPlaces.contains(place.id, in: favorites) {
                                        Image(systemName: "star.fill").accessibilityLabel("Saved place")
                                    }
                                }.padding(.vertical, 8)
                            }.foregroundStyle(.primary)
                        }
                    }
                }.listRowBackground(GlassBackground(shape: Rectangle()))
            }.glassListCanvas()
                .searchable(text: $search, prompt: "Find a mapped entrance")  // Adds the search bar.
                .navigationTitle(choosingStart ? "Starting point" : "Where to?")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
