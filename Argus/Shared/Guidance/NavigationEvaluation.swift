// NavigationEvaluation.swift
//
// This file measures how well the navigation engine performed on a recorded walk. During a field test,
// the tester marks moments such as "left route", "rejoined route", and "arrived". Each mark becomes an
// expected event with a time window around it. After the recording is replayed through the engine,
// `NavigationEvaluation.compare` matches the events the engine actually produced against those
// expectations. It reports how many were matched inside their window, which expected events never
// happened (missing), which happened but too early or too late (outside window), and which extra
// events appeared that nobody expected (unexpected). Matching is one-to-one, so a single real event
// can never be counted as satisfying two different expectations.

import Foundation

// One event we expect the engine to produce: its kind and the time window it should fall inside.
struct ExpectedNavigationEvent {
    let kind: NavigationEvent.Kind
    let earliest: Date
    let latest: Date
}

/// One-to-one matching prevents one actual event from satisfying multiple expected events.
struct NavigationEvaluation {
    let matched: Int
    let missing: [NavigationEvent.Kind]
    let unexpected: [NavigationEvent]
    let outsideWindow: [NavigationEvent]
    var summary: String {
        "\(matched) matched · \(missing.count) missing · \(unexpected.count) unexpected · \(outsideWindow.count) outside timing window"
    }

    // `kinds` limits the comparison to the event types we have expectations for (e.g. ignore turn events).
    static func compare(
        expected: [ExpectedNavigationEvent], actual: [NavigationEvent], kinds: Set<NavigationEvent.Kind>
    ) -> Self {
        var remaining = actual.filter { kinds.contains($0.kind) }  // Actual events not yet matched.
        var matched = 0
        var missing: [NavigationEvent.Kind] = []
        var late: [NavigationEvent] = []
        var unmatched: [ExpectedNavigationEvent] = []
        // Pass 1: for each expectation (earliest deadline first), take the earliest actual event of the
        // same kind that falls inside its window. Removing it prevents it being matched twice.
        for target in expected.sorted(by: { $0.latest < $1.latest }) {
            if let i = remaining.indices.filter({
                remaining[$0].kind == target.kind && remaining[$0].time >= target.earliest
                    && remaining[$0].time <= target.latest
            }).min(by: { remaining[$0].time < remaining[$1].time }) {
                matched += 1
                remaining.remove(at: i)
            } else {
                unmatched.append(target)
            }
        }
        // Do not consume an event outside one window if it can satisfy another expectation.
        // Pass 2 therefore runs only after every in-window match is done. For each expectation still
        // unmatched, the closest-in-time event of the right kind counts as "outside window"; if there
        // is none at all, the expectation is "missing".
        for target in unmatched {
            if let i = remaining.indices.filter({ remaining[$0].kind == target.kind }).min(by: {
                abs(remaining[$0].time.timeIntervalSince(target.earliest))
                    < abs(remaining[$1].time.timeIntervalSince(target.earliest))
            }) {
                late.append(remaining.remove(at: i))
            } else {
                missing.append(target.kind)
            }
        }
        // Anything left in `remaining` was never expected.
        return Self(matched: matched, missing: missing, unexpected: remaining, outsideWindow: late)
    }
}
