// NavigationCommand.swift
//
// This file defines the small set of voice commands a walker can say during navigation: repeat the
// last instruction, ask where they are, or stop navigation. The `parse` function takes the text that
// speech recognition heard and matches it against a fixed list of accepted phrases. The input is
// first normalized (lowercased, with punctuation and extra spaces removed) so that "Where am I?" and
// "where am i" are treated the same. Keeping the vocabulary deliberately small is a safety choice:
// if speech recognition mishears something, the result is simply `nil` (no command), and an
// unrecognized phrase can never accidentally stop or change the route.

import Foundation

/// A deliberately small command vocabulary. Unrecognized speech never stops or changes a route.
enum NavigationCommand: Equatable {
    case repeatInstruction, currentLocation, stop
    // Returns the matching command, or nil if the words are not one of the accepted phrases.
    static func parse(_ words: String) -> Self? {
        // Lowercase, split on every non-letter character (spaces, punctuation), and rejoin with single
        // spaces. Example: "Stop, navigation!" becomes "stop navigation".
        let normalized = words.lowercased().split { !$0.isLetter }.joined(separator: " ")
        switch normalized {
        case "repeat", "repeat instruction", "repeat the instruction": return .repeatInstruction
        case "where am i", "current location": return .currentLocation
        case "stop", "stop navigation", "end navigation": return .stop
        default: return nil
        }
    }
}
