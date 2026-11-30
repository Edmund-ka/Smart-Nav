// GuidanceOutput.swift
//
// This file turns navigation events into things the walker can hear and feel. When the navigation
// engine produces events (a turn is coming, the walker left the route, they arrived, and so on),
// `GuidanceOutput` speaks the event messages aloud through `SpeechOutput` and plays a matching haptic
// (vibration) pattern using the iPhone's Taptic Engine. Each kind of event gets a different pattern so
// that a user who cannot see the screen can tell them apart by touch: a success pattern on arrival, an
// error pattern when off route, one pulse for a left turn and two pulses for a right turn. It reads
// the user's speech-rate and haptics preferences from `UserDefaults`, which is where the Profile
// screen saves them.

import Combine
import SwiftUI

/// Reuses SpeechOutput. Events map to documented iOS feedback patterns and respect the user's preference.
final class GuidanceOutput: ObservableObject {
    private let speech = SpeechOutput()
    // Keep navigation events in the log while the shared audio session belongs to voice input.
    // (While the microphone is listening for a voice command, speaking would interrupt it.)
    var isListening = false
    // The background task that plays the double pulse for a right turn, kept so it can be cancelled.
    private var pulseTask: Task<Void, Never>?
    func announce(_ events: [NavigationEvent]) {
        guard !isListening, !events.isEmpty else { return }
        // Saved speech rate, or 0.5 (normal speed) if the user never changed it.
        let rate = UserDefaults.standard.object(forKey: "speechRate") as? Double ?? 0.5
        // Combine same-fix messages, and queue them behind anything still playing, so a turn,
        // obstacle alert, or arrival never cuts off the message before it.
        speech.enqueue(events.map(\.message).joined(separator: " "), rate: rate)
        // Haptics are on by default. Only the last (most recent) event decides which pattern plays.
        guard UserDefaults.standard.object(forKey: "guidanceHaptics") as? Bool ?? true, let kind = events.last?.kind
        else { return }
        pulseTask?.cancel()  // Stop a right-turn pattern that might still be in progress.
        switch kind {
        // Notification generators play Apple's built-in success / error / warning patterns.
        case .arrived: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .offRoute, .noRoute: UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .uncertain, .crossing, .accessibility, .demonstration, .obstacle:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        // Impact generators play a single physical "tap".
        case .turnLeft: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .turnRight:
            // Two medium pulses distinguish right from left; device/user testing is still required.
            // The task runs on the main actor because UIKit feedback must be triggered on the main thread.
            pulseTask = Task { @MainActor in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                // Wait 220 ms between pulses; if the task is cancelled during the wait, skip the second pulse.
                do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        // Any other event (started, rejoined, etc.) gets a light "selection" tick.
        default: UISelectionFeedbackGenerator().selectionChanged()
        }
    }
    // Speaks a single message immediately, used for "repeat instruction" and "where am I".
    func repeatMessage(_ message: String) {
        speech.speak(message, rate: UserDefaults.standard.object(forKey: "speechRate") as? Double ?? 0.5)
    }
    // Silences everything: cancels pending haptics and stops speech.
    func stop() {
        pulseTask?.cancel()
        speech.stop()
    }
}
