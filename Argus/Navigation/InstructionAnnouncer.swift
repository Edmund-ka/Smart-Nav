// InstructionAnnouncer.swift
//
// Chooses what to say about the route, and makes sure each sentence is said once. GPS readings arrive
// about once a second, so without bookkeeping the app would repeat "In 30 meters, turn left" every
// second. For each maneuver there are at most three announcements, each remembered by a key:
//
//   • "continue-N": right after the previous maneuver, when the next one is far away
//                   ("Continue for 200 meters.");
//   • "prepare-N":  when the maneuver is about 30 m ahead ("In 30 meters, turn left onto Main Street.");
//   • "now-N":      when it is within 10 m ("Turn left onto Main Street.").
//
// If a reading arrives late and the walker is already within 10 m, the "now" announcement is spoken and
// the "prepare" one is skipped, so the walker never hears an out-of-date distance. The destination step
// gets only a heads-up ("Your destination is about 30 meters ahead."); the arrival itself is announced
// by the navigation engine once `ArrivalDetector` confirms it. A new route (after rerouting) gets a new
// announcer, which resets all keys.
//
// `SpeechRepeatFilter` is a second, independent guard used by the speech manager: the same sentence is
// not spoken twice within a few seconds unless the user pressed Repeat.

import Foundation

struct InstructionAnnouncer {
    let configuration: NavigationConfiguration
    private(set) var announced = Set<String>()

    init(configuration: NavigationConfiguration = .standard) {
        self.configuration = configuration
    }

    /// The sentence spoken when navigation starts, e.g.
    /// "Starting navigation to TSU Library. In 120 meters, turn left onto John A Merritt Boulevard."
    mutating func startAnnouncement(destinationName: String, progress: RouteProgress, route: NavigationRoute) -> String
    {
        var sentence = "Starting navigation to \(destinationName)."
        if let index = progress.upcomingStepIndex {
            // The first instruction is part of this sentence, so do not repeat it as a "continue".
            announced.insert("continue-\(index)")
            if progress.distanceToManeuver <= configuration.immediateAnnouncementDistance {
                announced.formUnion(["prepare-\(index)", "now-\(index)"])
            } else if progress.distanceToManeuver <= configuration.prepareAnnouncementDistance {
                announced.insert("prepare-\(index)")
            }
            sentence +=
                " "
                + Self.instructionSentence(
                    route.steps[index], distance: progress.distanceToManeuver, configuration: configuration)
        } else {
            sentence += " Follow the route for \(Self.spokenDistance(progress.distanceRemaining))."
        }
        return sentence
    }

    /// Returns a new sentence to speak for this progress update, or nil when nothing new should be said.
    mutating func announcement(for progress: RouteProgress, route: NavigationRoute) -> String? {
        guard let index = progress.upcomingStepIndex, route.steps.indices.contains(index) else { return nil }
        let step = route.steps[index]
        let distance = progress.distanceToManeuver
        let isDestination = step.kind == .arrive || index == route.steps.count - 1

        // Close to the maneuver: say it now (not for the destination; arrival has its own confirmation).
        if distance <= configuration.immediateAnnouncementDistance {
            guard !isDestination, !announced.contains("now-\(index)") else { return nil }
            announced.formUnion(["now-\(index)", "prepare-\(index)", "continue-\(index)"])
            return Self.sentence(step.instruction)
        }

        // About 30 m away. If a reading is missed the next one still qualifies, so it cannot be skipped.
        if distance <= configuration.prepareAnnouncementDistance {
            guard !announced.contains("prepare-\(index)") else { return nil }
            announced.formUnion(["prepare-\(index)", "continue-\(index)"])
            return isDestination
                ? "Your destination is about \(Self.spokenDistance(distance)) ahead."
                : Self.instructionSentence(step, distance: distance, configuration: configuration)
        }

        // Far from the next maneuver: once, say how long to keep going.
        if distance >= configuration.continueAnnouncementMinimumDistance, !announced.contains("continue-\(index)") {
            announced.insert("continue-\(index)")
            return "Continue for \(Self.spokenDistance(distance))."
        }
        return nil
    }

    /// What the Repeat button says: the current instruction with its current distance.
    static func currentInstruction(
        progress: RouteProgress, route: NavigationRoute, destinationName: String,
        configuration: NavigationConfiguration = .standard
    ) -> String {
        guard let index = progress.upcomingStepIndex, route.steps.indices.contains(index) else {
            return "Continue to \(destinationName), \(spokenDistance(progress.distanceRemaining)) remaining."
        }
        let step = route.steps[index]
        if step.kind == .arrive || index == route.steps.count - 1 {
            return "\(destinationName) is about \(spokenDistance(progress.distanceToManeuver)) ahead."
        }
        return instructionSentence(step, distance: progress.distanceToManeuver, configuration: configuration)
    }

    /// "In 30 meters, turn left onto Main Street." or, when close, "Turn left onto Main Street."
    static func instructionSentence(
        _ step: NavigationStep, distance: Double, configuration: NavigationConfiguration
    ) -> String {
        if distance <= configuration.immediateAnnouncementDistance { return sentence(step.instruction) }
        return "In \(spokenDistance(distance)), \(lowercasingFirstLetter(step.instruction))."
    }

    /// Rounds for speech: nearest 5 m below 100 m, nearest 10 m below 1 km, then tenths of a kilometre.
    static func spokenDistance(_ meters: Double) -> String {
        let value = max(0, meters)
        if value < 100 {
            let rounded = max(5, Int((value / 5).rounded()) * 5)
            return "\(rounded) meters"
        }
        if value < 1000 { return "\(Int((value / 10).rounded()) * 10) meters" }
        let kilometres = (value / 100).rounded() / 10
        return String(format: "%.1f kilometers", kilometres)
    }

    /// Ensures a provider instruction ends with one full stop.
    static func sentence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasSuffix(".") ? trimmed : trimmed + "."
    }

    /// "Turn left onto Main St" becomes "turn left onto Main St" so it reads well after "In 30 meters,".
    static func lowercasingFirstLetter(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix(".") { trimmed.removeLast() }
        guard let first = trimmed.first else { return trimmed }
        return first.lowercased() + trimmed.dropFirst()
    }
}

/// Stops the same sentence from being spoken twice within a short interval.
struct SpeechRepeatFilter {
    var interval: TimeInterval
    private var lastText: String?
    private var lastTime: Date?

    init(interval: TimeInterval = NavigationConfiguration.standard.duplicateSpeechInterval) {
        self.interval = interval
    }

    /// Returns true when `text` should be spoken now, and remembers it.
    mutating func shouldSpeak(_ text: String, at time: Date) -> Bool {
        if text == lastText, let lastTime, time.timeIntervalSince(lastTime) < interval { return false }
        lastText = text
        lastTime = time
        return true
    }

    mutating func reset() {
        lastText = nil
        lastTime = nil
    }
}
