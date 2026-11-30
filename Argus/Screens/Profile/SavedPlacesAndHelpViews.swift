// SavedPlacesAndHelpViews.swift
//
// This file contains two supporting views for the Profile tab. `SavedPlacesView` lists the campus
// destinations with an on/off switch next to each one, so the user can mark favourite places. Saved
// places are then shown first, with a star, in the place picker. The switches read and write a single
// comma-separated text setting through the `SavedPlaces` helper, using a custom `Binding` that converts
// between "is this place saved?" (a Bool for the toggle) and the stored text. `InformationPage` is a
// simple reusable layout for help text: a large icon followed by a list of paragraphs. It is used
// inside the expandable help sections on the Profile screen.

import SwiftUI

/// Supporting profile content: saved-place switches and inline help text.
struct SavedPlacesView: View {
    @AppStorage("favoritePlaces") private var favorites = ""  // e.g. "boyd,library".
    var body: some View {
        List {
            Group {
                ForEach(CampusPlace.places) { place in
                    // A hand-made Binding: `get` answers whether the place is saved, and `set` updates
                    // the stored string when the toggle is flipped.
                    Toggle(
                        isOn: Binding(
                            get: {
                                SavedPlaces.contains(place.id, in: favorites)
                            },
                            set: { saved in
                                favorites = SavedPlaces.updating(place.id, saved: saved, in: favorites)
                            })
                    ) { Label(place.name, systemImage: place.icon) }
                }
            }.listRowBackground(GlassBackground(shape: Rectangle()))
        }.glassListCanvas().navigationTitle("Saved places").navigationBarTitleDisplayMode(.inline)
    }
}

/// Inline help content reused by Profile disclosure sections.
struct InformationPage: View {
    let icon: String
    let paragraphs: [String]
    var body: some View {
        Group {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: icon).font(.poppins(.largeTitle)).foregroundStyle(AppColors.accent)
                    .accessibilityHidden(true)
                // `id: \.self` uses each paragraph's text as its identity in the list.
                ForEach(paragraphs, id: \.self) {
                    // `fixedSize(vertical: true)` lets long text wrap onto as many lines as it needs.
                    Text($0).font(.poppins(.body)).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }
    }
}
