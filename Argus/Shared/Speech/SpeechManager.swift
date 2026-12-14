// SpeechManager.swift
//
// Speaks navigation instructions. It builds on the existing `SpeechOutput` (which already hands speech
// to VoiceOver when VoiceOver is running) and adds what turn-by-turn guidance needs:
//
//   • Mute: instructions still appear on screen, but nothing is spoken. The choice is remembered.
//   • No overlap: a new instruction replaces one still playing, so outdated directions are never
//     queued up behind the current one.
//   • No repeats: `SpeechRepeatFilter` drops a sentence identical to the one spoken moments ago.
//   • Repeat: the Repeat button always speaks the current instruction, even when muted, because the
//     user explicitly asked to hear it.
//   • Haptics: arrival and leaving the route also vibrate, respecting the Profile haptics switch.

import Combine
import Foundation
import UIKit

final class SpeechManager: ObservableObject {
    private static let mutedKey = "navigationSpeechMuted"

    @Published var isMuted: Bool {
        didSet {
            UserDefaults.standard.set(isMuted, forKey: Self.mutedKey)
            if isMuted { output.stop() }
        }
    }
    /// The last instruction sent for speech, shown for reference and used by tests of the screen.
    @Published private(set) var lastSpoken: String?

    private let output = SpeechOutput()
    private var repeatFilter = SpeechRepeatFilter()

    init() {
        isMuted = UserDefaults.standard.bool(forKey: Self.mutedKey)
    }

    /// Speaking rate chosen on the Profile tab (0.5 is the system's normal rate).
    private var rate: Double { UserDefaults.standard.object(forKey: "speechRate") as? Double ?? 0.5 }

    /// Speaks a navigation instruction unless muted or just spoken.
    func announce(_ text: String, at time: Date = Date()) {
        guard !text.isEmpty, repeatFilter.shouldSpeak(text, at: time) else { return }
        lastSpoken = text
        guard !isMuted else { return }
        output.speak(text, rate: rate)  // `speak` interrupts anything older, so instructions never overlap.
    }

    /// Speaks `text` now because the user asked (Repeat button), bypassing mute and the repeat filter.
    func repeatInstruction(_ text: String) {
        lastSpoken = text
        output.speak(text, rate: rate)
    }

    /// Stops speech immediately and forgets recent sentences, e.g. when navigation ends or reroutes.
    func stop() {
        output.stop()
        repeatFilter.reset()
    }

    enum Feedback { case arrived, offRoute }

    /// Plays a vibration pattern when the Profile "haptics" preference is on (it is on by default).
    func feedback(_ kind: Feedback) {
        guard UserDefaults.standard.object(forKey: "guidanceHaptics") as? Bool ?? true else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(kind == .arrived ? .success : .warning)
    }
}
