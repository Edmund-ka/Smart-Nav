// NavigationEventsView.swift
//
// This file is the event log screen, shown after a guided walk or a replay. At the top, an Evaluation
// section shows which source and map version were used and how many GPS readings were accepted or
// rejected. If expected events are supplied (from the tester's marks on a recorded walk), it also shows
// the comparison summary from `NavigationEvaluation`: how many expected events were matched, missing,
// unexpected, or outside their time window. Below that it lists every event the engine produced, in
// sensor time, with the message, the clock time, how far along the route it happened, and, for turns
// and obstacles, the decision distance. A Share button exports the whole log as plain text so it can
// be included in a test report.

import SwiftUI

/// The event log always distinguishes observations from an expected-event comparison.
struct NavigationEventsView: View {
    @Environment(\.dismiss) private var dismiss
    let session: NavigationSession
    let expected: [ExpectedNavigationEvent]?  // nil when there are no tester marks to compare with.
    var body: some View {
        List {
            Section("Evaluation") {
                Text("\(session.source.rawValue) · \(session.route.graphID) · \(session.route.graphVersion)")
                Text("\(session.acceptedReadings) accepted · \(session.rejectedReadings) rejected readings")
                if let expected {
                    // Only compare the event kinds that have expectations.
                    Text(
                        NavigationEvaluation.compare(
                            expected: expected, actual: session.events, kinds: Set(expected.map(\.kind))
                        ).summary)
                    Text("Expected times come from manual marks; they are not surveyed ground truth.").font(.caption)
                } else {
                    Text("Event log only. No independent expected-event annotations supplied.")
                }
                ShareLink("Share event log", item: report)  // Opens the iOS share sheet with the text report.
            }
            Section("Events in sensor time") {
                ForEach(session.events) { event in
                    VStack(alignment: .leading) {
                        Text(event.message)
                        Text(
                            "\(event.time.formatted(date: .omitted, time: .standard)) · \(Int(event.progressMeters)) m"
                        ).font(.caption)
                        if let distance = event.distanceToDecision {
                            Text("Decision distance: \(Int(distance)) m").font(.caption)
                        }
                    }
                }
            }
        }.detailCanvas().navigationTitle("Evaluation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
    // Plain-text report: two header lines, then one line per event separated by " | ".
    private var report: String {
        ([
            "Argus \(session.source.rawValue) evaluation",
            "Dataset: \(session.route.graphID) / \(session.route.graphVersion)",
        ]
            + session.events.map {
                "\($0.time.timeIntervalSince1970) | \($0.kind.rawValue) | \($0.progressMeters) m | \($0.message)"
            }).joined(separator: "\n")
    }
}
