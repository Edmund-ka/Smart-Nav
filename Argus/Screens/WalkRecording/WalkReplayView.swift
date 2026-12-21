// WalkReplayView.swift
//
// This file replays a recorded walk through the navigation engine, so a walk captured in the field can
// be tested again and again without going back outside. It shows a map with the planned route in blue
// and the recorded GPS track in orange, which grows as playback advances, plus a marker at the current
// recorded position. Playback runs on a timer that measures real elapsed time with a `ContinuousClock`
// and multiplies it by the chosen speed (1x or 4x). On each tick, every recorded GPS reading whose time
// has now been reached is fed into a `NavigationSession`, and any events it produces are shown and
// spoken. Even at 4x speed no reading is ever skipped, and each reading keeps its original timestamp, so
// the engine makes exactly the same decisions it would have made live. The Navigation evaluation sheet
// compares the engine's events with the tester's marks. The recording itself is never modified.

import MapKit
import SwiftUI

/// Replays timestamped raw GPS against the approximate demo route, without rewriting the recording.
struct WalkReplayView: View {
    let walk: WalkData
    let exportURL: URL?  // nil for the bundled reference walk, which has no file to export.
    private static let route = SimulationRoute()
    @State private var elapsed = 0.0  // Seconds of recording time played so far.
    @State private var count = 0  // Number of readings already fed to the engine.
    @State private var playing = false
    @State private var speed = 4.0
    @State private var session: NavigationSession?
    @State private var showingEvaluation = false
    private var positions: [NavigationPosition] { ReplayInputs.positions(for: walk) }
    @State private var alert: String?  // Most recent engine message.
    @StateObject private var speaker = GuidanceOutput()
    @AppStorage("speechRate") private var speechRate = 0.5
    @Environment(\.scenePhase) private var scenePhase

    // Total length of the recording: until it ended, or until the last reading if that is later.
    private var duration: Double {
        max(walk.ended ?? walk.started, positions.last?.time ?? walk.started).timeIntervalSince(walk.started)
    }

    var body: some View {
        Map {
            // Blue line: the route the engine is following.
            if let route = session?.route {
                MapPolyline(coordinates: route.coordinates.map(\.clCoordinate)).stroke(.blue, lineWidth: 5)
            }
            // Before playback, show the whole recording so the user can inspect the walk.
            // Orange line: recorded GPS, up to the current reading during playback.
            MapPolyline(
                coordinates: positions.prefix(count == 0 && !playing ? positions.count : count).map {
                    $0.coordinate.clCoordinate
                }
            )
            .stroke(.orange, lineWidth: 3)
            if let first = walk.readings.first { Marker("Start", coordinate: first.coordinate).tint(.green) }
            if let last = walk.readings.last { Marker("Finish", coordinate: last.coordinate) }
            if count > 0 {
                Marker(
                    "Recorded position", systemImage: "figure.walk",
                    coordinate: positions[count - 1].coordinate.clCoordinate
                )
                .tint(.orange)
            }
        }
        .navigationTitle("Recorded walk")
        // Control panel pinned to the bottom of the map.
        .safeAreaInset(edge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(
                            walk.graphSnapshot == nil ? "Approximate route" : "Saved route", systemImage: "circle.fill"
                        )
                        .foregroundStyle(.blue)
                        Label("Recorded GPS", systemImage: "circle.fill").foregroundStyle(.orange)
                    }.font(.poppins(.caption, weight: .semibold))
                    ProgressView(value: elapsed, total: max(duration, 1)).tint(AppColors.accent)
                        .accessibilityLabel("Replay progress")
                    HStack {
                        Text(
                            "\(Duration.seconds(elapsed).formatted(.time(pattern: .minuteSecond))) / \(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))"
                        )
                        Spacer()
                        Text("\(count) of \(walk.readings.count) fixes")
                    }.monospacedDigit().font(.poppins(.footnote, weight: .semibold))
                    if let motion = walk.motion, let compass = walk.compass {
                        Text("\(motion.count) motion · \(compass.count) compass").font(.poppins(.caption))
                    }
                    // The most recent manual mark that has been reached in playback.
                    if let mark = walk.marks?.last(where: { $0.time.timeIntervalSince(walk.started) <= elapsed }) {
                        Text("Walk mark: \(mark.label)")
                    }
                    if let alert { Text(alert).font(.poppins(.headline)) }
                    HStack {
                        RoundIconButton(symbol: "arrow.counterclockwise", label: "Restart replay") {
                            reset()
                            playing = true
                        }
                        PrimaryButton(
                            title: playing ? "Pause" : elapsed >= duration || count == 0 ? "Replay" : "Resume",
                            icon: playing ? "pause.fill" : "play.fill"
                        ) {
                            if elapsed >= duration { reset() }
                            playing.toggle()
                            if !playing { speaker.stop() }
                        }
                    }
                    HStack {
                        Button("Evaluation", systemImage: "chart.bar.fill") { showingEvaluation = true }
                            .frame(minHeight: 44)
                        Spacer()
                        Picker("Playback speed", selection: $speed) {
                            Text("1×").tag(1.0)
                            Text("4×").tag(4.0)
                        }.pickerStyle(.segmented).frame(width: 100)
                    }
                    if let exportURL { ShareLink("Export walk data", item: exportURL) }
                }.padding(18)
            }.frame(maxHeight: 340).scrollBounceBehavior(.basedOnSize)
                .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
        }
        // Playback advances by elapsed clock time; speed changes never skip detector input fixes.
        // The task runs while playing and the app is active; SwiftUI cancels it when either changes.
        .task(id: playing && scenePhase == .active) {
            guard playing, scenePhase == .active else { return }
            // ContinuousClock measures real elapsed time and is not affected by changes to the device clock.
            let clock = ContinuousClock()
            var previous = clock.now
            repeat {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                let now = clock.now
                // Real time since the last tick, split into whole seconds and attoseconds (10⁻¹⁸ s).
                let delta = previous.duration(to: now).components
                previous = now
                elapsed = min(duration, elapsed + speed * (Double(delta.seconds) + Double(delta.attoseconds) / 1e18))
                // Feed every original fix to the detector, even when several are due in one accelerated tick.
                while count < walk.readings.count {
                    let reading = positions[count]
                    guard reading.time.timeIntervalSince(walk.started) <= elapsed else { break }
                    // `now: reading.time` evaluates the reading at its own recorded time.
                    let newEvents = session?.receive(reading, now: reading.time) ?? []
                    if let last = newEvents.last {
                        alert = last.message
                        speaker.announce(newEvents)
                    }
                    count += 1
                }
            } while elapsed < duration
            playing = false
        }
        .onAppear { if session == nil { reset() } }
        // Evaluation sheet, comparing engine events with the tester's marks.
        .sheet(isPresented: $showingEvaluation) {
            if let session {
                NavigationStack {
                    NavigationEventsView(session: session, expected: ReplayInputs.expectations(for: walk))
                }
            }
        }
        .onDisappear {
            playing = false
            speaker.stop()
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                playing = false
                speaker.stop()
            }
        }
    }

    /// Start again with a fresh detector so previous alerts cannot affect the next playback.
    private func reset() {
        elapsed = 0
        count = 0
        session = try? ReplayInputs.session(for: walk)
        alert = nil
        speaker.stop()
    }
}
