// VoiceDestinationParser.swift
//
// This file works out what place the user meant from the words speech recognition heard. It handles
// a plain destination ("the library"), and phrases with a starting point such as "from Boyd Hall to the
// library", "take me to the library from here", or "from current location to Boyd". It splits the
// sentence around the words "from" and "to", then looks for place names in each part. Matching is done
// on whole words, so a word that merely contains "boyd" or "library" inside it does not count. If
// exactly one destination is found it succeeds; if none or more than one is found, or the starting
// point cannot be understood, it returns a specific error whose message tells the user what to say
// instead. The result uses Swift's `Result` type, which holds either a success value or an error. No
// microphone or GPS work happens here, which makes it easy to test.

import Foundation

/// A recognized destination and an optional starting-point change. No GPS or microphone work happens here.
struct VoiceDestinationParser {
    // Where the walk should start, if the user said one.
    enum Origin {
        case currentLocation
        case place(CampusPlace)  // An enum case can carry an associated value, here the place.
    }

    let destination: CampusPlace
    let origin: Origin?  // nil means the user did not mention a starting point; leave it unchanged.

    /// Accepts place names and phrases such as “from Boyd Hall to the library.”
    static func parse(_ transcript: String) -> Result<VoiceDestinationParser, InputError> {
        let words = transcript.lowercased()
        var destinationWords = words
        var originWords: String?

        // Split the sentence into the origin part and the destination part.
        if let from = words.range(of: "from ") {
            let afterFrom = String(words[from.upperBound...])
            if let to = afterFrom.range(of: " to ") {
                // "from A to B": origin is A, destination is B.
                originWords = String(afterFrom[..<to.lowerBound])
                destinationWords = String(afterFrom[to.upperBound...])
            } else {
                // "B from A": destination is before "from", origin is after it.
                originWords = afterFrom
                destinationWords = String(words[..<from.lowerBound])
            }
        }

        // Exactly one destination must be named.
        let destinations = matchedPlaces(in: destinationWords)
        guard destinations.count == 1, let destination = destinations.first else {
            return .failure(destinations.count > 1 ? .ambiguousDestination : .unknownDestination)
        }

        var origin: Origin?
        if let originWords {
            let origins = matchedPlaces(in: originWords)
            if origins.count == 1, let place = origins.first {
                origin = .place(place)
            } else if originWords.contains("current location")
                || originWords.trimmingCharacters(in: .whitespacesAndNewlines) == "here"
            {
                origin = .currentLocation
            } else {
                // "from" was said, but the starting point was not understood.
                return .failure(.unknownOrigin)
            }
        }
        return .success(VoiceDestinationParser(destination: destination, origin: origin))
    }

    // Match whole words so unrelated words containing “boyd” or “library” do not resolve to a place.
    private static func matchedPlaces(in words: String) -> [CampusPlace] {
        // Split into a set of whole words (any non-letter character is a separator).
        let tokens = Set(words.split { !$0.isLetter }.map(String.init))
        // Each built-in place has one keyword: "library" for the library, "boyd" for Boyd Hall.
        return CampusPlace.places.filter { tokens.contains($0.id == "library" ? "library" : "boyd") }
    }

    // The ways parsing can fail, each with a helpful spoken message.
    enum InputError: Error {
        case ambiguousDestination, unknownDestination, unknownOrigin

        var message: String {
            switch self {
            case .ambiguousDestination:
                return "Choose one destination: TSU Library or Boyd Hall."
            case .unknownDestination:
                return "Try saying TSU Library or Boyd Hall, or choose from the list."
            case .unknownOrigin:
                return
                    "I couldn’t identify the starting point. Try ‘from Boyd Hall to the library,’ or use the Location menu."
            }
        }
    }
}
