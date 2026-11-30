// SpeechOutput.swift
//
// This file gives the app one shared way to speak instructions aloud. Normally it uses Apple's text-to-
// speech engine, `AVSpeechSynthesizer`, at the speech rate the user chose. If VoiceOver (the iPhone's
// built-in screen reader for blind users) is turned on, it instead sends the text to VoiceOver as an
// accessibility announcement, so Argus does not talk over VoiceOver with a second voice. There are two
// ways to speak. `speak` interrupts whatever is playing and is used when the user asks for something
// right now, like "repeat". `enqueue` waits its turn behind anything already playing, so one guidance
// alert never cuts off another. While speaking, the audio session "ducks" (lowers the volume of) other
// audio such as music, and a short pause is added after each message so alerts stay distinct.

import AVFAudio
import Combine
import UIKit

/// Gives Home and both replay screens the same speech and VoiceOver behavior.
final class SpeechOutput: ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    /// Silence after each queued message so back-to-back alerts stay distinct.
    private static let gap: TimeInterval = 0.6  // Seconds.

    /// Speak one instruction at the user's preferred rate, replacing any previous instruction.
    /// Use this for something the user just asked to hear, such as Repeat.
    func speak(_ message: String, rate: Double) {
        stop()
        say(message, rate: rate, queued: false)
    }

    /// Speak after anything already playing or waiting, so guidance never cuts itself off.
    func enqueue(_ message: String, rate: Double) {
        say(message, rate: rate, queued: true)
    }

    // Stops the current utterance immediately and clears any that are waiting.
    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func say(_ message: String, rate: Double, queued: Bool) {
        if UIAccessibility.isVoiceOverRunning {
            // A queued announcement waits for VoiceOver to finish speaking instead of replacing it.
            let text = NSAttributedString(string: message, attributes: [.accessibilitySpeechQueueAnnouncement: queued])
            UIAccessibility.post(notification: .announcement, argument: text)
            return
        }

        // Lower other audio while the instruction plays; do not capture microphone input here.
        // `.playback` keeps speech audible even when the silent switch is on; `.spokenAudio` tells iOS
        // this is speech. `try?` ignores errors because speech should still be attempted if this fails.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? audio.setActive(true)
        let utterance = AVSpeechUtterance(string: message)
        utterance.rate = Float(rate)  // The synthesizer expects a Float; 0.5 is the default rate.
        utterance.postUtteranceDelay = Self.gap
        // AVSpeechSynthesizer plays utterances in order, so a new one waits for the current one.
        synthesizer.speak(utterance)
    }
}
