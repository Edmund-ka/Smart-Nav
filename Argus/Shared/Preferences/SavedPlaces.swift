// SavedPlaces.swift
//
// This file manages the user's list of saved (favourite) places. The list is stored as a single text
// value in the app's preferences, with place IDs separated by commas, for example "boyd,library".
// Storing it as one string lets SwiftUI's `@AppStorage` keep it in `UserDefaults` with no extra code.
// `contains` checks whether a given place ID is saved, matching whole IDs exactly so that an ID like
// "lib" would not falsely match "library". `updating` adds or removes an ID and returns the new string,
// using a set so that an ID can never appear twice and sorting so the stored text is always in the
// same order.

import Foundation

/// Keeps the existing comma-separated preference format, with exact ID matching.
enum SavedPlaces {
    // Splitting on commas gives whole IDs, so the comparison is exact rather than a substring search.
    static func contains(_ id: String, in value: String) -> Bool {
        value.split(separator: ",").contains(Substring(id))
    }

    // Returns the updated comma-separated string after saving (`saved == true`) or removing the ID.
    static func updating(_ id: String, saved: Bool, in value: String) -> String {
        var ids = Set(value.split(separator: ",").map(String.init))
        if saved { ids.insert(id) } else { ids.remove(id) }
        return ids.sorted().joined(separator: ",")
    }
}
