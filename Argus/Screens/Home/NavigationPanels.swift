// NavigationPanels.swift
//
// The cards Home shows for each journey state, kept apart from HomeView so each one is short:
//
//   • RouteStatusCard: "Finding a walking route…" or why a route could not be found.
//   • RoutePreviewCard: destination, distance, walking time, arrival time, Start and Cancel.
//   • InstructionBanner: the large next-maneuver banner at the top during navigation.
//   • NavigationControlBar: remaining time and distance, Repeat, Mute and End during navigation.
//   • ArrivalCard: the arrival confirmation, with a reminder that entrances are not verified.
//
// `NavigationFormat` turns metres and seconds into short display text.

import SwiftUI

enum NavigationFormat {
    static func distance(_ meters: Double) -> String {
        if meters < 1000 { return "\(Int((max(0, meters) / 5).rounded()) * 5) m" }
        return String(format: "%.1f km", meters / 1000)
    }

    static func duration(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    static func arrivalTime(after seconds: Double, from start: Date = Date()) -> String {
        start.addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened)
    }

    /// Spoken versions for VoiceOver, e.g. "350 meters", "5 minutes".
    static func spokenDuration(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }
}

/// Shown while a route is being calculated or after it failed.
struct RouteStatusCard: View {
    let destination: NavigationDestination?
    let state: NavigationState
    var onRetry: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let destination {
                Text(destination.name).font(.poppins(.title3, weight: .bold)).accessibilityAddTraits(.isHeader)
            }
            if case .failed(let message) = state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.poppins(.subheadline))
                HStack(spacing: 12) {
                    PrimaryButton(title: "Try again", icon: "arrow.clockwise", action: onRetry)
                    secondaryButton("Cancel", action: onCancel)
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding a walking route…").font(.poppins(.subheadline))
                }
                .accessibilityElement(children: .combine)
                secondaryButton("Cancel", action: onCancel)
            }
        }
    }
}

/// The route preview: summary numbers and the Start Navigation button.
struct RoutePreviewCard: View {
    let destination: NavigationDestination
    let route: NavigationRoute
    let calculatedAt: Date
    var onStart: () -> Void
    var onSimulate: () -> Void
    var onCancel: () -> Void

    private var walkingTime: Double { route.distance / route.walkingSpeed(default: 1.3) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name).font(.poppins(.title3, weight: .bold)).accessibilityAddTraits(.isHeader)
                if let subtitle = destination.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
                }
            }
            // Arrival time uses the moment shown, so it stays current while the preview is open.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                HStack(spacing: 16) {
                    stat(NavigationFormat.duration(walkingTime), "walk", "figure.walk")
                    stat(
                        NavigationFormat.distance(route.distance), "distance",
                        "point.topleft.down.to.point.bottomright.curvepath")
                    stat(NavigationFormat.arrivalTime(after: walkingTime, from: context.date), "arrival", "clock")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(NavigationFormat.spokenDuration(walkingTime)) walk, \(Int(route.distance)) meters, arriving around \(NavigationFormat.arrivalTime(after: walkingTime, from: context.date))"
                )
            }
            ForEach(route.advisories, id: \.self) { notice in
                Label(notice, systemImage: "info.circle").font(.poppins(.caption))
            }
            HStack(spacing: 12) {
                PrimaryButton(title: "Start", icon: "location.north.fill", action: onStart)
                    .accessibilityLabel("Start navigation")
                secondaryButton("Cancel", action: onCancel)
            }
            Button(action: onSimulate) {
                Label("Simulate this walk (testing)", systemImage: "play.circle")
                    .font(.poppins(.footnote, weight: .semibold)).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Moves a simulated walker along the route without using GPS")
        }
    }

    private func stat(_ value: String, _ label: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(value, systemImage: icon).font(.poppins(.headline, weight: .semibold))
            Text(label).font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
        }
    }
}

/// The large instruction banner at the top during navigation.
struct InstructionBanner: View {
    let route: NavigationRoute
    let progress: RouteProgress
    let state: NavigationState
    let destinationName: String
    let spokenInstruction: String?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .bold))
                .frame(width: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(distanceText).font(.poppins(.title, weight: .bold))
                Text(title).font(.poppins(.headline, weight: .semibold)).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(state == .rerouting ? Color.orange : AppColors.ink, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            state == .rerouting ? "Recalculating route" : (spokenInstruction ?? "\(distanceText), \(title)")
        )
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var step: NavigationStep? {
        progress.upcomingStepIndex.flatMap { route.steps.indices.contains($0) ? route.steps[$0] : nil }
    }

    private var symbol: String {
        if state == .rerouting { return "arrow.triangle.2.circlepath" }
        return step?.kind.symbolName ?? "flag.checkered"
    }

    private var title: String {
        if state == .rerouting { return "Recalculating route…" }
        guard let step else { return "Continue to \(destinationName)" }
        return step.kind == .arrive ? destinationName : step.instruction
    }

    private var distanceText: String {
        state == .rerouting ? "Off route" : NavigationFormat.distance(progress.distanceToManeuver)
    }
}

/// Bottom controls during navigation.
struct NavigationControlBar: View {
    @ObservedObject var navigation: NavigationManager
    @ObservedObject var speech: SpeechManager
    let progress: RouteProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if navigation.isSimulating {
                Label("Simulated walk: GPS is not used", systemImage: "play.circle.fill")
                    .font(.poppins(.caption, weight: .semibold)).foregroundStyle(.orange)
            }
            if let problem = navigation.guidanceProblem {
                HStack {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.poppins(.caption))
                    Spacer(minLength: 8)
                    Button("Try again") { navigation.retryReroute() }
                        .font(.poppins(.caption, weight: .semibold)).frame(minHeight: 44)
                }
            }
            signalWarning
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(NavigationFormat.duration(progress.timeRemaining)).font(.poppins(.title2, weight: .bold))
                    Text(
                        "\(NavigationFormat.distance(progress.distanceRemaining)) · arrive \(NavigationFormat.arrivalTime(after: progress.timeRemaining))"
                    )
                    .font(.poppins(.subheadline)).foregroundStyle(AppColors.secondaryInk)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(NavigationFormat.spokenDuration(progress.timeRemaining)) remaining, \(Int(progress.distanceRemaining)) meters, arriving around \(NavigationFormat.arrivalTime(after: progress.timeRemaining))"
                )
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                circleButton(
                    speech.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    speech.isMuted ? "Unmute directions" : "Mute directions"
                ) {
                    speech.isMuted.toggle()
                }
                circleButton("arrow.counterclockwise", "Repeat instruction") { navigation.repeatInstruction() }
                Button {
                    navigation.endNavigation()
                } label: {
                    Text("End").font(.poppins(.headline, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End navigation")
            }
        }
    }

    /// Shows a warning when GPS readings are imprecise or have stopped arriving.
    private var signalWarning: some View {
        TimelineView(.periodic(from: .now, by: 2)) { context in
            let silent = navigation.lastReadingTime.map { context.date.timeIntervalSince($0) > 10 } ?? true
            if !navigation.isSimulating && (navigation.readingQuality == .imprecise || silent) {
                Label(
                    silent ? "Waiting for GPS…" : "Weak GPS signal. Directions may lag.",
                    systemImage: "location.slash"
                )
                .font(.poppins(.caption, weight: .semibold)).foregroundStyle(.orange)
            }
        }
    }

    private func circleButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(GlassBackground(shape: Circle()))
                .overlay(Circle().strokeBorder(AppColors.ink.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Shown after arrival is confirmed.
struct ArrivalCard: View {
    let destination: NavigationDestination?
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("You have arrived", systemImage: "flag.checkered")
                .font(.poppins(.title3, weight: .bold)).accessibilityAddTraits(.isHeader)
            if let destination { Text(destination.name).font(.poppins(.headline)) }
            Text("Arrival is measured at the end of the walking route. It does not confirm a specific entrance.")
                .font(.poppins(.caption)).foregroundStyle(AppColors.secondaryInk)
            PrimaryButton(title: "Done", icon: "checkmark", action: onDone)
        }
    }
}

/// A plain outlined button used for Cancel.
func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(.poppins(.headline, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 56)
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(AppColors.ink.opacity(0.3), lineWidth: 1.5))
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}
