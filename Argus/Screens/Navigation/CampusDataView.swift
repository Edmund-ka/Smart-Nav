// CampusDataView.swift
//
// This file is the "Campus map data" screen, reached from the Profile tab. It lets the user inspect
// the map Argus is currently using before trusting it: the map's name and version, how many nodes and
// paths it has, how many paths have been verified in the field, where the data came from and under
// what license, the full validation report, and the list of building entrances with their
// verification status. It also lets the user import a different map file (Argus JSON or GeoJSON) using
// the system file picker, or switch back to the map bundled with the app. Importing a file never marks
// anything as verified; it only checks the file's structure, because a validator cannot prove that a
// survey actually happened.

import SwiftUI
import UniformTypeIdentifiers

/// Inspect provenance and validation before selecting a dataset. Importing never changes verification flags.
struct CampusDataView: View {
    @EnvironmentObject private var maps: CampusMapStore
    @State private var importing = false  // Shows the file picker when true.
    var body: some View {
        List {
            if let graph = maps.graph {
                Section("Current campus map") {
                    Text(graph.name)
                    Text("Version \(graph.version) · \(graph.nodes.count) nodes · \(graph.edges.count) paths")
                    Text(
                        graph.isDemonstration
                            ? "Demonstration only — approximate trace" : "Imported dataset — inspect verification below"
                    )
                    Text("\(graph.edges.filter { $0.verification == .verified }.count) field-verified paths")
                }
                Section("Sources") {
                    // `enumerated()` gives each source an index (`offset`) to use as its ID in the list.
                    ForEach(Array(graph.sources.enumerated()), id: \.offset) { _, source in
                        VStack(alignment: .leading) {
                            Text(source.name)
                            Text(source.license).font(.caption)
                            // Only show a tappable link for secure https addresses.
                            if let url = URL(string: source.url), url.scheme == "https" {
                                Link("Source and attribution", destination: url)
                            }
                        }
                    }
                }
                Section("Validation") {
                    // `textSelection` lets the user copy the report text.
                    Text(GraphValidator.validate(graph).summary).font(.caption).textSelection(.enabled)
                }
                Section("Entrances") {
                    ForEach(graph.nodes.filter(\.isEntrance)) { node in
                        Text("\(node.name) · \(node.verification.rawValue)")
                    }
                }
            }
            Section {
                Button("Import campus graph", systemImage: "square.and.arrow.down") { importing = true }
                Button("Use bundled demonstration map") { maps.useBundledMap() }
                Text(
                    "Import a documented Argus JSON or GeoJSON graph. A field checker and date are required for verified records. Import validation checks structure; it cannot prove a survey happened."
                ).font(.caption)
            }
            if let error = maps.error { Text(error).foregroundStyle(.red) }
        }
        .detailCanvas().navigationTitle("Campus map data")
        // The system file picker, limited to JSON and GeoJSON files, one file at a time.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .geoJSON], allowsMultipleSelection: false) {
            result in
            // `result` is a Result: on success, take the first chosen file and import it.
            if case .success(let urls) = result, let url = urls.first { maps.importGraph(from: url) }
        }
    }
}
