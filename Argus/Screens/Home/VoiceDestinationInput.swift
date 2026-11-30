// VoiceDestinationInput.swift
//
// This file listens to the user's voice and turns it into text using Apple's Speech framework. When
// the user taps the voice field, `start()` first asks for Speech Recognition and microphone permission,
// then sets up the audio session for recording. It uses `AVAudioEngine` to capture microphone audio
// and "taps" the microphone input so that every small chunk of sound (a buffer) is passed to an
// `SFSpeechAudioBufferRecognitionRequest`. The recognizer sends back partial transcripts as the user
// speaks, which appear live on screen. Listening ends when the recognizer decides the phrase is final,
// when the user taps again, or after 12 seconds, whichever comes first. The final text is then given to
// Home through the `onResult` closure. A random session ID protects against a common bug with
// asynchronous code: if the user cancels and starts again, late callbacks from the old session check
// the ID, see it no longer matches, and do nothing. `cancel()` cleans everything up and can safely be
// called more than once.

import AVFAudio
import Combine
import Speech
import UIKit

// One explicit listening session. Cancellation also invalidates pending permission requests.
final class VoiceDestinationInput: ObservableObject {
    @Published private(set) var listening = false  // Microphone is capturing.
    @Published private(set) var preparing = false  // Waiting for permissions or audio setup.
    @Published private(set) var transcript = ""  // What has been recognized so far.
    @Published var message: String?  // A status or error message for the user.
    var onResult: ((String) -> Void)?  // Receives the final recognized text.
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    // Changing this ID makes callbacks from a cancelled permission/listening session harmless.
    private var session = UUID()
    private var tapped = false  // Whether a microphone tap is installed and must be removed.

    /// Ask for permissions, attach microphone audio to recognition, and listen for at most 12 seconds.
    func start() async {
        cancel()  // End any previous session first.
        let id = UUID()
        session = id
        preparing = true
        transcript = ""
        message = nil
        // Wrap the callback-based permission API so it can be awaited like an async function.
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        // If the user cancelled while the permission dialog was open, stop here.
        guard session == id else { return }
        guard speech == .authorized else {
            preparing = false
            message = "Allow Speech Recognition in Settings, or choose a destination from the list."
            return
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard session == id else { return }
        guard microphone else {
            preparing = false
            message = "Allow microphone access in Settings, or choose a destination from the list."
            return
        }
        // A US English recognizer; it may be unavailable (e.g. offline without on-device support).
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            preparing = false
            message = "Speech recognition is unavailable. Try again or choose a destination."
            return
        }
        do {
            // `.playAndRecord` allows the microphone; `.measurement` turns off extra audio processing,
            // which suits speech recognition; Bluetooth headsets are allowed.
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true  // Show words on screen as they are recognized.
            self.request = request
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            // A sample rate or channel count of zero means there is no usable microphone (e.g. some simulators).
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            // Every 1024-sample chunk of microphone audio is appended to the recognition request.
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            tapped = true
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                // The recognizer calls back on a background thread; UI state must change on the main actor.
                Task { @MainActor in
                    guard let self, self.session == id else { return }
                    if let result { self.transcript = result.bestTranscription.formattedString }
                    if result?.isFinal == true {
                        self.finish()
                    } else if error != nil {
                        self.message = "Listening ended. Try again or choose a destination."
                        self.cancel()
                    }
                }
            }
            engine.prepare()
            try engine.start()
            preparing = false
            listening = true
            // A short vibration confirms that listening has started (unless haptics are turned off).
            if UserDefaults.standard.object(forKey: "guidanceHaptics") as? Bool ?? true {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            // Automatically finish after 12 seconds.
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                self?.finish()
            }
        } catch {
            cancel()
            message = "The microphone could not start. Try again or choose a destination."
        }
    }

    /// Send the latest recognized words to Home only after ending microphone capture.
    func finish() {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        cancel()
        if text.isEmpty { message = "I didn’t catch that. Try again or choose a destination." } else { onResult?(text) }
    }

    /// Release this session’s tap, recognition task, and timeout. Safe to call repeatedly.
    func cancel() {
        // Only deactivate the audio session if this object actually started using it.
        let ownedAudioSession = tapped || engine.isRunning
        session = UUID()  // Invalidates callbacks from the old session.
        timeout?.cancel()
        timeout = nil
        engine.stop()
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
        preparing = false
        if ownedAudioSession {
            // `.notifyOthersOnDeactivation` lets music or other apps resume their audio.
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
