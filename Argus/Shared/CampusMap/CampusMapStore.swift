// CampusMapStore.swift
//
// This file holds `CampusMapStore`, the object that owns whichever campus map the app is currently
// using and shares it with every screen. It is an `ObservableObject`, so when its `@Published`
// properties change, SwiftUI automatically redraws any view that reads them. On launch it loads a map
// the user previously imported (saved in the app's Application Support folder), or falls back to the
// walked route bundled with the app. It also lets the user import a new map file or go back to the
// bundled one. A key safety rule is that a broken import never replaces the last map that worked: the
// new file is fully loaded and validated first, and only then swapped in.

import Combine
import Foundation

/// Owns the selected map. Invalid imports never replace the last usable graph.
final class CampusMapStore: ObservableObject {
    // A fresh random ID every time the graph changes. Views can watch this single value to know
    // "the map was replaced" without comparing two whole graphs.
    @Published private(set) var revision = UUID()
    // `private(set)` means other code can read the graph but only this class can change it.
    @Published private(set) var graph: CampusGraph? {
        didSet { revision = UUID() }  // Property observer: runs after every assignment to `graph`.
    }
    @Published private(set) var error: String?  // Last load/import error message, shown in the UI.
    // Where an imported map is saved on the phone so it is still there the next time the app opens.
    private let url = URL.applicationSupportDirectory.appending(path: "campus-map.json")
    init() {
        do {
            // Use the saved imported map if one exists, otherwise the bundled walked route.
            graph = try FileManager.default.fileExists(atPath: url.path) ? CampusGraph.load(url) : CampusGraph.homeMap()
            // Upgrade the old supplied demo selection while preserving independently imported campus maps.
            if graph?.id == "boyd-library-demo" { graph = try CampusGraph.homeMap() }
        } catch {
            // If the saved file is corrupt, remember the error and fall back to the bundled map.
            // `try?` turns a failure into `nil` instead of throwing again.
            self.error = error.localizedDescription
            graph = try? CampusGraph.homeMap()
        }
    }
    // Imports a map file the user picked (e.g. from the Files app).
    func importGraph(from source: URL) {
        // Files outside the app's sandbox need temporary permission to be read. `defer` guarantees the
        // permission is released when the function exits, whether it succeeds or fails.
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        do {
            // Load and validate first; if this throws, the current graph is left untouched.
            let candidate = try CampusGraph.load(source)
            let data = try JSONEncoder().encode(candidate)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // `.atomic` writes to a temporary file and then renames it, so a crash mid-write cannot
            // leave a half-written map on disk.
            try data.write(to: url, options: .atomic)
            graph = candidate
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    // Throws away any imported map and returns to the walked route that ships with the app.
    func useBundledMap() {
        do {
            let bundled = try CampusGraph.homeMap()
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            graph = bundled
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
