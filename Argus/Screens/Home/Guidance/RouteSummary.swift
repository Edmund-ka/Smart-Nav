// RouteSummary.swift
//
// This file contains two small views used on the Home screen. `RouteSummary` is the card shown after
// a route has been planned but before guidance starts. It shows the destination's name and icon, the
// route length, an estimated walking time (assuming 1.25 metres per second), the number of turns, and a
// row of chips with important facts: where the route starts, whether it begins with stairs, and how
// trustworthy the map data is (verified, walk-confirmed, or unverified). VoiceOver reads the whole card
// as one item. `ListeningPulse` draws two white rings that expand and fade behind the microphone icon
// while the app is listening, giving a clear visual signal that the microphone is on.

import SwiftUI

/// The planned route on Home before guidance starts: destination, distance, time and route facts.
struct RouteSummary: View {
    let route: PlannedRoute
    let destination: CampusPlace
    let originNote: String?
    let liveReady: Bool  // True when live GPS guidance is permitted on this route.

    // Time = distance ÷ speed. 1.25 m/s is a typical walking pace; converted to minutes, at least 1.
    private var minutes: Int { max(1, Int((route.distance / 1.25 / 60).rounded())) }
    // Count of turn instructions on the route.
    private var turns: Int {
        RouteInstructions.make(for: route).filter { $0.kind == .turnLeft || $0.kind == .turnRight }.count
    }
    private var hasStairs: Bool { route.steps.contains { $0.edge.stairs == .yes } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: destination.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(AppColors.accent.gradient, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(destination.name).font(.poppins(.headline, weight: .semibold))
                    // e.g. "180 m · 2 min walk · 2 turns" (adds "s" unless there is exactly one turn).
                    Text("\(Int(route.distance)) m · \(minutes) min walk · \(turns) turn\(turns == 1 ? "" : "s")")
                        .font(.poppins(.subheadline)).foregroundStyle(AppColors.secondaryInk)
                }
                Spacer(minLength: 0)
            }
            // Fact chips scroll sideways if they do not fit.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let originNote { chip(originNote, "figure.walk") }
                    if hasStairs { chip("Stairs at start", "figure.stairs") }
                    chip(
                        route.isVerified ? "Verified map" : liveReady ? "Walk-confirmed route" : "Unverified map",
                        liveReady ? "checkmark.seal.fill" : "exclamationmark.triangle")
                }
            }
        }
        .padding(12)
        .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // Builds one small rounded fact label.
    private func chip(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon).font(.poppins(.caption, weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(AppColors.ink.opacity(0.07), in: Capsule())
    }
}

/// Expanding rings behind the microphone while Argus is listening.
struct ListeningPulse: View {
    @State private var expand = false
    var body: some View {
        ZStack {
            // Two rings; the second starts 0.7 s later so they ripple outward one after another.
            ForEach(0..<2) { ring in
                Circle().stroke(.white.opacity(0.7), lineWidth: 2)
                    .frame(width: 34, height: 34)
                    .scaleEffect(expand ? 1.9 : 1)
                    .opacity(expand ? 0 : 0.8)
                    .animation(
                        .easeOut(duration: 1.4).repeatForever(autoreverses: false).delay(Double(ring) * 0.7),
                        value: expand)
            }
        }
        .onAppear { expand = true }  // Flipping the value starts the repeating animation.
        .accessibilityHidden(true)
    }
}
