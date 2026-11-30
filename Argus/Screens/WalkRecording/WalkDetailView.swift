// WalkDetailView.swift
//
// This file shows the details of one saved walk. At the top is a map with the recorded GPS path drawn
// as a line, plus Start and Finish markers. Below that are the walk's measurements: how long it took,
// the estimated distance, how many GPS readings were captured, the average reported GPS accuracy, and
// how many motion and compass samples were recorded. If the tester marked events during the walk,
// they are listed with the number of seconds after the start when each happened. Buttons let the user
// replay the walk through the navigation engine, export the walk's JSON file using the share sheet,
// rename it, or delete it after a confirmation. The view stores only the walk's ID and looks the walk
// up in the shared recorder each time it draws, so a rename or deletion shows up immediately.

import MapKit
import SwiftUI

/// Reads the latest saved walk by ID so renames and deletions update this screen.
struct WalkDetailView: View {
    let walkID: UUID
    @EnvironmentObject private var recorder: WalkRecorder
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""  // Text field contents while renaming.
    @State private var renaming = false
    @State private var deleting = false
    // Always fetch the current version of the walk from the recorder.
    private var walk: WalkData? { recorder.walks.first { $0.id == walkID } }
    var body: some View {
        Group {
            if let walk {
                List {
                    Group {
                        Section {
                            // Map of the recorded path.
                            Map {
                                MapPolyline(coordinates: walk.readings.map(\.coordinate)).stroke(
                                    AppColors.accent, lineWidth: 4)
                                if let first = walk.readings.first {
                                    Marker("Start", coordinate: first.coordinate).tint(.green)
                                }
                                if let last = walk.readings.last { Marker("Finish", coordinate: last.coordinate) }
                            }.frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 16))
                                .accessibilityLabel("Recorded walk map. Measurements follow below.")
                            Text(walk.title).font(.poppins(.title, weight: .bold))
                            Text(walk.started.formatted()).foregroundStyle(AppColors.secondaryInk)
                        }
                        Section {
                            // Duration shown as minutes:seconds.
                            LabeledContent(
                                "Duration",
                                value: Duration.seconds(walk.duration).formatted(.time(pattern: .minuteSecond)))
                            LabeledContent("Estimated distance", value: "\(Int(walk.measuredDistance)) m")
                            LabeledContent("GPS fixes", value: "\(walk.readings.count)")
                            if let mean = walk.meanReportedAccuracy {
                                LabeledContent("Mean reported GPS accuracy", value: "±\(Int(mean)) m")
                            }
                            // Older recordings may not have motion or compass data at all.
                            LabeledContent("Motion samples", value: walk.motion.map { "\($0.count)" } ?? "Unavailable")
                            LabeledContent(
                                "Compass samples", value: walk.compass.map { "\($0.count)" } ?? "Unavailable")
                        } header: {
                            Text("Measurements")
                        } footer: {
                            Text(
                                "Distance is estimated from GPS after excluding poor fixes and implausible jumps. Reported GPS accuracy is not independently measured position error."
                            )
                        }
                        // Manual marks with their time offset from the start of the walk.
                        if let marks = walk.marks, !marks.isEmpty {
                            Section("Event marks") {
                                ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                                    LabeledContent(
                                        mark.label, value: "\(Int(mark.time.timeIntervalSince(walk.started))) s")
                                }
                            }
                        }
                        // Actions.
                        Section {
                            NavigationLink {
                                WalkReplayView(walk: walk, exportURL: recorder.fileURL(for: walk))
                            } label: {
                                Label("Replay recorded walk", systemImage: "play.circle")
                            }
                            // Shares the walk's JSON file (AirDrop, Files, email, etc.).
                            ShareLink(item: recorder.fileURL(for: walk)) {
                                Label("Export walk data", systemImage: "square.and.arrow.up")
                            }
                            Button("Rename walk", systemImage: "pencil") {
                                name = walk.name ?? ""
                                renaming = true
                            }
                            Button("Delete walk", role: .destructive) { deleting = true }
                        }
                        if let message = recorder.message, !message.isEmpty { Text(message).font(.poppins(.caption)) }
                    }.listRowBackground(GlassBackground(shape: Rectangle()))
                }.glassListCanvas()
                    // Rename pop-up with a text field.
                    .alert("Rename walk", isPresented: $renaming) {
                        TextField("Walk name", text: $name)
                        Button("Save") { recorder.rename(walk, to: name) }
                        Button("Cancel", role: .cancel) {}
                    }
                    // Delete confirmation. Close the screen only if the deletion actually succeeded.
                    .confirmationDialog("Delete this saved walk?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete walk", role: .destructive) {
                            recorder.delete(walk)
                            if !recorder.walks.contains(where: { $0.id == walkID }) { dismiss() }
                        }
                    }
            } else {
                ContentUnavailableView("Walk unavailable", systemImage: "figure.walk")
            }
        }.navigationTitle("Walk details").navigationBarTitleDisplayMode(.inline)
    }
}
