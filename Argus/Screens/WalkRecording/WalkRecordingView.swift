// WalkRecordingView.swift
//
// This file is the Record tab, where a tester records a real walk to evaluate Argus in the field. The
// top card changes with the recorder's state. Before recording it shows a Start button. While
// recording, it shows live statistics (elapsed time, number of GPS readings, latest accuracy) that
// refresh every second, a menu to mark events as they happen ("Turn", "Left route", "Rejoined route",
// "Arrived"), and a Stop button. After stopping, it lets the user name and save the walk or discard it
// after a confirmation. Below that is the list of saved walks, each opening a detail screen and
// deletable with a swipe. There is also a bundled reference recording of the Boyd Hall to library walk
// that can be replayed even on a phone that has never recorded anything. All the recording work is done
// by the shared `WalkRecorder`, which is owned by `MainTabView`, so switching tabs does not interrupt
// a recording.

import MapKit
import SwiftUI

/// Recording controls and saved walks share the recorder owned by MainTabView.
struct WalkRecordingView: View {
    @EnvironmentObject private var maps: CampusMapStore
    @EnvironmentObject private var recorder: WalkRecorder
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var walkName = ""
    @State private var deleting: WalkData?  // The walk waiting for delete confirmation.
    @State private var discard = false

    // Decode the bundled reference once; it is not a new recording from this phone.
    // A `static let` initialised by a closure runs only once, the first time it is used.
    private static let sample: WalkData? = {
        guard let url = Bundle.main.url(forResource: "BoydWalkSample", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(WalkData.self, from: data)
    }()

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            TabHeading(title: "Record")
                            if recorder.draft == nil {
                                VStack(alignment: .leading, spacing: 20) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text("New walk").font(.poppins(.title, weight: .bold))
                                            Text("Track your route, distance and time.")
                                                .font(.poppins(.subheadline)).fixedSize(
                                                    horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 4)
                                        if !typeSize.isAccessibilitySize {
                                            Image(systemName: "figure.walk")
                                                .font(.system(size: 44, weight: .medium))
                                                .frame(width: 76, height: 76)
                                                .background(.white.opacity(0.12), in: Circle())
                                                .overlay(Circle().stroke(.white.opacity(0.25)))
                                                .accessibilityHidden(true)
                                        }
                                    }.foregroundStyle(.white)
                                    PrimaryButton(title: "Start recording", icon: "record.circle") {
                                        recorder.start(graph: maps.graph)
                                    }
                                }.routePanel()
                                tip("iphone", "Keep Argus open while recording. You can switch tabs.")
                                    .padding(.horizontal, 8).foregroundStyle(AppColors.secondaryInk)
                            }
                            if let walk = recorder.draft {
                                VStack(alignment: .leading, spacing: 14) {
                                    Label(
                                        recorder.recording ? "Recording walk" : "Save this walk?",
                                        systemImage: recorder.recording ? "record.circle.fill" : "checkmark.circle.fill"
                                    )
                                    .font(.poppins(.title3, weight: .bold))
                                    .foregroundStyle(recorder.recording ? Color.red : AppColors.ink)
                                    if recorder.recording {
                                        // TimelineView redraws its content every second so the elapsed time ticks.
                                        TimelineView(.periodic(from: .now, by: 1)) { context in
                                            metrics(walk, duration: context.date.timeIntervalSince(walk.started))
                                        }
                                        Menu {
                                            ForEach(["Turn", "Left route", "Rejoined route", "Arrived"], id: \.self) {
                                                label in
                                                Button(label) { recorder.mark(label) }
                                            }
                                        } label: {
                                            Label("Mark an event", systemImage: "flag.fill").frame(minHeight: 48)
                                        }
                                        if let mark = walk.marks?.last {
                                            Text("Last mark: \(mark.label)").font(.poppins(.caption))
                                        }
                                        PrimaryButton(title: "Stop recording", icon: "stop.fill") { recorder.stop() }
                                    } else {
                                        // Stopped but not saved: show final numbers, a name field, Save and Discard.
                                        metrics(walk, duration: walk.duration)
                                        TextField("Walk name (optional)", text: $walkName).textFieldStyle(
                                            .roundedBorder)
                                        PrimaryButton(title: "Save walk", icon: "checkmark") {
                                            recorder.save(name: walkName)
                                            // Only clear the name field if the save worked (the draft is gone).
                                            if recorder.draft == nil { walkName = "" }
                                        }
                                        Button("Discard recording", role: .destructive) { discard = true }.frame(
                                            minHeight: 44)
                                    }
                                }
                                .padding(16).background(.white, in: RoundedRectangle(cornerRadius: 24))
                            }
                            if let message = recorder.message, !message.isEmpty {
                                Text(message).font(.poppins(.callout)).foregroundStyle(AppColors.secondaryInk)
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                    Section {
                        if recorder.walks.isEmpty {
                            HStack(spacing: 14) {
                                Image(systemName: "shoeprints.fill").font(.title2)
                                    .frame(width: 48, height: 48).background(AppColors.mist, in: Circle())
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("No saved walks yet").font(.poppins(.subheadline, weight: .semibold))
                                    Text("Your walks stay on this iPhone.")
                                        .font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                                }
                            }.padding(.vertical, 9)
                        }
                        ForEach(recorder.walks) { walk in
                            NavigationLink {
                                WalkDetailView(walkID: walk.id)
                            } label: {
                                HStack(spacing: Spacing.m) {
                                    IconBadge(
                                        symbol: "point.topleft.down.to.point.bottomright.curvepath.fill",
                                        tint: AppColors.ink)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(walk.title).font(.poppins(.headline))
                                        Text(
                                            "\(Int(walk.duration / 60)) min · \(Int(walk.measuredDistance)) m · \(walk.readings.count) fixes"
                                        )
                                        .font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                                    }
                                }.padding(.vertical, 6)
                            }
                            // Swipe left on a row to reveal a Delete button.
                            .swipeActions { Button("Delete", role: .destructive) { deleting = walk } }
                        }
                    } header: {
                        SectionHeading(title: "Saved walks")
                    }
                    // The bundled reference walk, hidden if the same walk has already been saved on this phone.
                    if let sample = Self.sample, !recorder.walks.contains(where: { $0.id == sample.id }) {
                        Section {
                            NavigationLink {
                                WalkReplayView(walk: sample, exportURL: nil)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "play.fill").font(.headline)
                                        .frame(width: 48, height: 48)
                                        .foregroundStyle(AppColors.ink)
                                        .background(AppColors.accent.opacity(0.24), in: Circle())
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Boyd Hall → Library").font(.poppins(.subheadline, weight: .semibold))
                                        Text(
                                            "Replay recorded GPS · \(Duration.seconds(sample.duration).formatted(.time(pattern: .minuteSecond)))"
                                        )
                                        .font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                                    }
                                }.padding(.vertical, 9)
                            }
                        } header: {
                            SectionHeading(title: "Sample walk")
                        }
                    }
                }
            }.tabCanvas().navigationTitle("Record")
                .confirmationDialog("Discard this unsaved recording?", isPresented: $discard, titleVisibility: .visible)
            {
                Button("Discard recording", role: .destructive) {
                    recorder.discard()
                    walkName = ""
                }
            }
                // The dialog is shown while `deleting` is non-nil. This custom Binding converts the optional
                // walk into the Bool the dialog needs, and clears it when the dialog closes.
                .confirmationDialog(
                    "Delete this saved walk?",
                    isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                    titleVisibility: .visible
                ) {
                    Button("Delete walk", role: .destructive) {
                        if let walk = deleting { recorder.delete(walk) }
                        deleting = nil
                    }
                }

        }
    }

    // A row of three statistic tiles: elapsed time, GPS reading count, and latest accuracy.
    private func metrics(_ walk: WalkData, duration: TimeInterval) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            StatTile(
                value: Duration.seconds(max(0, duration)).formatted(.time(pattern: .minuteSecond)), label: "Elapsed")
            StatTile(value: "\(walk.readings.count)", label: "GPS fixes")
            StatTile(value: walk.readings.last.map { "±\(Int($0.accuracyMeters)) m" } ?? "—", label: "Accuracy")
        }
    }

    // One small tip line with an icon.
    private func tip(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).frame(width: 18)
        }
        .font(.poppins(.caption))
    }
}
