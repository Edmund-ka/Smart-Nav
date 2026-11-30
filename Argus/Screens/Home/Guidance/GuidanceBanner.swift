// GuidanceBanner.swift
//
// This file draws what the walker sees on the Home screen during guidance. `GuidanceStep` decides what
// the top banner should say right now: the icon, title, detail line, distance, and color. It looks at
// the engine's status first (arrived, off route, weak GPS, and so on). While following the route, it
// shows, in priority order, a nearby staged obstacle, the stairs at the start of the route, the next
// turn or crossing, or simply "Continue to" the destination with the distance remaining. It uses the
// smoothly animated progress value, so the distance counts down continuously between GPS fixes.
// `GuidanceBanner` is the colored banner itself, with a LIVE or SIMULATED tag. `GuidancePanel` is the
// bottom card during guidance: estimated time and distance left, a progress bar, the GPS accuracy, an
// optional speed slider for simulations, and buttons to repeat, give a voice command, or end. When the
// walker arrives, the panel switches to an arrival summary. Smaller private views at the bottom build
// the individual pieces.

import SwiftUI

/// What the top banner shows. Derived from the engine state plus the smoothly animated progress,
/// so the distance counts down continuously between GPS fixes.
struct GuidanceStep: Equatable {
    var id: String  // Changes when the instruction changes, which triggers the icon bounce animation.
    var icon: String
    var title: String
    var detail: String?
    var distance: Int?  // Whole metres to the instruction, or nil when no distance applies.
    var tint: Color  // Banner background color.

    static let navy = AppColors.ink
    static let warning = Color(red: 0.93, green: 0.45, blue: 0.13)  // Orange.
    static let success = Color(red: 0.11, green: 0.6, blue: 0.4)  // Green.

    static func make(session: NavigationSession, progress: Double, destination: String) -> Self {
        // Non-following states each have one fixed banner.
        switch session.status {
        case .arrived:
            return Self(
                id: "arrived", icon: "flag.checkered", title: "You've arrived", detail: destination, distance: nil,
                tint: success)
        case .stopped:
            return Self(id: "stopped", icon: "stop.circle", title: "Guidance ended", distance: nil, tint: navy)
        case .offRoute:
            return Self(
                id: "off", icon: "arrow.uturn.backward", title: "Off route",
                detail: "Head back to the highlighted path", distance: nil, tint: warning)
        case .waiting:
            return Self(
                id: "waiting", icon: "location.magnifyingglass", title: "Finding your position…",
                detail: "Stand at the start of the route", distance: nil, tint: navy)
        case .uncertain:
            return Self(
                id: "uncertain", icon: "location.slash", title: "Weak GPS signal",
                detail: session.lastInstruction, distance: nil, tint: warning)
        case .following:
            break  // Continue below to pick the most relevant instruction.
        }
        // A detected obstacle takes the banner from its alert distance until just past it,
        // unless a turn comes first.
        if let obstacle = session.obstacles.first(where: {
            progress >= $0.meters - $0.alertMeters && progress <= $0.meters + 3
        }),
            !session.instructions.contains(where: {
                ($0.kind == .turnLeft || $0.kind == .turnRight) && $0.meters >= progress - 2
                    && $0.meters < obstacle.meters
            })
        {
            let meters = max(0, Int((obstacle.meters - progress).rounded()))
            return Self(
                id: obstacle.id, icon: obstacle.icon, title: obstacle.title, detail: obstacle.detail,
                distance: meters <= 2 ? nil : meters, tint: warning)
        }
        // If the first edge is a staircase, keep showing the stairs instruction until near its bottom.
        if let first = session.route.steps.first, first.edge.stairs == .yes, progress < first.edge.lengthMeters - 4 {
            return Self(
                id: "stairs", icon: "figure.stairs", title: "Take the stairs down",
                detail: "Then follow the sidewalk", distance: Int(first.edge.lengthMeters - progress), tint: navy)
        }
        // The next manoeuvre ahead (or up to 2 m behind, so it does not vanish the moment it is reached).
        let maneuvers: Set<NavigationEvent.Kind> = [.turnLeft, .turnRight, .crossing, .accessibility]
        if let next = session.instructions.first(where: { $0.meters >= progress - 2 && maneuvers.contains($0.kind) }) {
            let meters = max(0, Int((next.meters - progress).rounded()))
            let now = meters <= 5  // Within 5 m: say "now" and hide the distance.
            let tint = meters <= 12 ? AppColors.accent : navy  // Turns pink when close.
            switch next.kind {
            case .turnLeft, .turnRight:
                let side = next.kind == .turnLeft ? "left" : "right"
                return Self(
                    id: next.id, icon: next.kind == .turnLeft ? "arrow.turn.up.left" : "arrow.turn.up.right",
                    title: now ? "Turn \(side) now" : "Turn \(side)",
                    detail: now ? nil : "Then continue toward \(destination)", distance: now ? nil : meters,
                    tint: tint)
            case .crossing:
                return Self(
                    id: next.id, icon: "figure.walk.crossing", title: "Crossing ahead", detail: "Check conditions",
                    distance: meters, tint: tint)
            default:
                return Self(
                    id: next.id, icon: "exclamationmark.triangle.fill", title: next.message, distance: meters,
                    tint: tint)
            }
        }
        // Nothing else ahead: continue straight to the destination.
        let remaining = max(0, Int((session.route.distance - progress).rounded()))
        return Self(
            id: "continue", icon: "arrow.up", title: "Continue to \(destination)",
            detail: remaining <= 25 ? "The entrance is just ahead" : nil, distance: remaining, tint: navy)
    }
}

// The large colored banner at the top of the screen during guidance.
struct GuidanceBanner: View {
    let session: NavigationSession
    let display: GuidanceDisplay
    let destination: String
    let simulated: Bool

    var body: some View {
        let step = GuidanceStep.make(session: session, progress: display.progress, destination: destination)
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle().fill(.white.opacity(0.18))
                Image(systemName: step.icon).font(.system(size: 30, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))  // Animate between icons.
                    .symbolEffect(.bounce, value: step.id)  // Bounce when the instruction changes.
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 0) {
                if let distance = step.distance {
                    Text("\(distance) m").font(.poppins(.title, weight: .bold)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                }
                // The title is larger when there is no distance line above it.
                Text(step.title).font(.poppins(step.distance == nil ? .title3 : .headline, weight: .semibold))
                    .lineLimit(2).minimumScaleFactor(0.8)
                if let detail = step.detail {
                    Text(detail).font(.poppins(.caption)).opacity(0.85).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.trailing, 64)  // Leave room for the LIVE/SIMULATED tag.
        .foregroundStyle(.white)
        .padding(16)
        .frame(minHeight: 100)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .topTrailing) { ModeTag(simulated: simulated).padding(14) }
        .background(step.tint.gradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        .animation(.snappy(duration: 0.35), value: step.distance)
        .animation(.smooth(duration: 0.45), value: step.id)
        .animation(.smooth(duration: 0.45), value: step.tint)
        // VoiceOver reads the whole banner as one element and knows it changes frequently.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

// Small "LIVE" (red dot) or "SIMULATED" (white dot) tag with a blinking dot.
private struct ModeTag: View {
    var simulated: Bool
    var body: some View {
        HStack(spacing: 4) {
            // `phaseAnimator` cycles the dot's opacity between 1.0 and 0.3 forever.
            Circle().fill(simulated ? Color.white : Color.red).frame(width: 7, height: 7)
                .phaseAnimator([1.0, 0.3]) { dot, phase in
                    dot.opacity(phase)
                } animation: { _ in
                    .easeInOut(duration: 0.8)
                }
            Text(simulated ? "SIMULATED" : "LIVE").font(.system(size: 10, weight: .heavy)).tracking(0.8)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.white.opacity(0.18), in: Capsule())
        .accessibilityLabel(simulated ? "Simulated walk" : "Live GPS guidance")
    }
}

/// Bottom panel while guiding: time and distance remaining, animated progress, and controls.
struct GuidancePanel: View {
    let session: NavigationSession
    let display: GuidanceDisplay
    let destination: String
    let simulated: Bool
    let listening: Bool
    /// Walking-speed multiplier for a simulated walk; nil during live guidance.
    var speed: Binding<Double>?
    // Actions supplied by HomeView for each button.
    var onRepeat: () -> Void
    var onVoice: () -> Void
    var onEnd: () -> Void
    var onDone: () -> Void
    var onLog: () -> Void

    var body: some View {
        Group {
            if session.status == .arrived {
                arrival.transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                active.transition(.opacity)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: session.status == .arrived)
    }

    private var remaining: Double { max(0, session.route.distance - display.progress) }

    // The panel during the walk.
    private var active: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(eta).font(.poppins(.title2, weight: .bold)).contentTransition(.numericText())
                    Text("\(Int(remaining.rounded())) m · arrive \(arrivalTime)")
                        .font(.poppins(.subheadline)).foregroundStyle(AppColors.secondaryInk).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                }
                Spacer()
                SignalChip(session: session, simulated: simulated)
            }
            // Fraction of the route completed (guarding against dividing by zero).
            RouteProgressBar(fraction: session.route.distance > 0 ? display.progress / session.route.distance : 0)
            if let speed { WalkSpeedControl(speed: speed) }
            HStack(spacing: 12) {
                CircleControl(icon: "speaker.wave.2.fill", label: "Repeat instruction", action: onRepeat)
                CircleControl(
                    icon: listening ? "waveform" : "mic.fill",
                    label: listening ? "Finish voice command" : "Voice command: repeat, where am I, or stop",
                    highlighted: listening, action: onVoice)
                Spacer()
                Button(action: onEnd) {
                    Label("End", systemImage: "xmark").font(.poppins(.headline, weight: .semibold))
                        .foregroundStyle(.white).padding(.horizontal, 28).frame(minHeight: 52)
                        .background(Color.red.gradient, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End navigation")
            }
        }
        .animation(.snappy, value: Int(remaining))
    }

    // The panel after arriving: summary of distance and time, with Event log and Done buttons.
    private var arrival: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 52))
                .foregroundStyle(GuidanceStep.success).symbolEffect(.bounce, value: session.status == .arrived)
            Text("Arrived at \(destination)").font(.poppins(.title3, weight: .bold)).multilineTextAlignment(.center)
            Text("\(Int(session.route.distance)) m walked in \(duration)").font(.poppins(.subheadline))
                .foregroundStyle(AppColors.secondaryInk)
            HStack(spacing: 12) {
                Button("Event log", systemImage: "list.bullet.rectangle", action: onLog)
                    .font(.poppins(.subheadline, weight: .semibold)).frame(minHeight: 48)
                    .padding(.horizontal, 18).background(AppColors.ink.opacity(0.08), in: Capsule())
                    .buttonStyle(.plain)
                Button(action: onDone) {
                    Text("Done").font(.poppins(.headline, weight: .semibold)).padding(.horizontal, 36)
                        .frame(minHeight: 48).background(AppColors.accent, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // Walking pace used for time estimates: the measured speed once it is meaningful, else 1.25 m/s.
    private var pace: Double { session.speed > 0.6 ? session.speed : 1.25 }
    // Estimated minutes remaining (rounded up), or "Almost there" within 15 m.
    private var eta: String {
        let minutes = Int((remaining / pace / 60).rounded(.up))
        return remaining < 15 ? "Almost there" : minutes <= 1 ? "1 min" : "\(minutes) min"
    }
    // Clock time of arrival, e.g. "2:45 PM".
    private var arrivalTime: String {
        Date().addingTimeInterval(remaining / pace).formatted(date: .omitted, time: .shortened)
    }
    // Walk duration from the first to the last event, formatted as minutes:seconds.
    private var duration: String {
        guard let first = session.events.first?.time, let last = session.events.last?.time else { return "—" }
        let seconds = Int(last.timeIntervalSince(first))
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}

/// Speeds up a simulated walk for demos and screen recordings.
private struct WalkSpeedControl: View {
    @Binding var speed: Double
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tortoise.fill").foregroundStyle(AppColors.secondaryInk)
            Slider(value: $speed, in: NavigationController.demoSpeeds, step: 0.5).tint(AppColors.accent)
            Image(systemName: "hare.fill").foregroundStyle(AppColors.secondaryInk)
            Text(label).font(.poppins(.subheadline, weight: .semibold)).monospacedDigit()
                .frame(width: 40, alignment: .trailing)
                .contentTransition(.numericText())
                .animation(.snappy, value: speed)
        }
        .font(.system(size: 14))
        // For VoiceOver, the whole row is one "adjustable" control: swipe up/down changes speed by 0.5.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Walking speed")
        .accessibilityValue(label)
        .accessibilityAdjustableAction { direction in
            let range = NavigationController.demoSpeeds
            switch direction {
            case .increment: speed = min(range.upperBound, speed + 0.5)
            case .decrement: speed = max(range.lowerBound, speed - 0.5)
            @unknown default: break
            }
        }
    }
    // Shows "2×" for whole numbers and "2.5×" otherwise.
    private var label: String { speed.rounded() == speed ? "\(Int(speed))×" : String(format: "%.1f×", speed) }
}

// Shows GPS accuracy, colored green (≤10 m), yellow (≤20 m), orange (worse), grey (no fix), purple (simulated).
private struct SignalChip: View {
    let session: NavigationSession
    let simulated: Bool
    var body: some View {
        let accuracy = session.position?.accuracy
        let color: Color =
            simulated
            ? .purple
            : accuracy == nil ? .gray : accuracy! <= 10 ? .green : accuracy! <= 20 ? .yellow : .orange
        HStack(spacing: 6) {
            Image(systemName: simulated ? "play.circle.fill" : "location.fill").font(.system(size: 11, weight: .bold))
                .foregroundStyle(color).symbolEffect(.pulse, isActive: !simulated)
            Text(simulated ? "Simulated" : accuracy.map { "GPS ±\(Int($0.rounded())) m" } ?? "Locating…")
                .font(.poppins(.caption, weight: .semibold)).monospacedDigit()
        }
        .padding(.horizontal, 10).frame(minHeight: 30)
        .background(color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

// A horizontal progress bar with a walking figure that moves toward a finish flag.
private struct RouteProgressBar: View {
    var fraction: Double
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let clamped = min(1, max(0, fraction))  // Keep within 0...1.
            ZStack(alignment: .leading) {
                Capsule().fill(AppColors.ink.opacity(0.1)).frame(height: 8)  // Track.
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [AppColors.accent.opacity(0.55), AppColors.accent], startPoint: .leading,
                            endPoint: .trailing)
                    )
                    .frame(width: max(8, width * clamped), height: 8)  // Filled portion.
                Image(systemName: "flag.checkered").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppColors.ink).frame(width: 24, height: 24)
                    .offset(x: width - 24)  // Flag pinned to the right end.
                Image(systemName: "figure.walk").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(AppColors.accent, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2.5)).shadow(color: .black.opacity(0.2), radius: 3)
                    // Walker positioned at the progress point, kept from overlapping the flag.
                    .offset(x: max(0, min(width - 52, width * clamped - 14)))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 30)
        // VoiceOver reads it as "Route progress, 40 percent".
        .accessibilityElement()
        .accessibilityLabel("Route progress")
        .accessibilityValue("\(Int(min(1, max(0, fraction)) * 100)) percent")
    }
}

// A 52-point round button used for Repeat and Voice command.
private struct CircleControl: View {
    let icon: String
    let label: String
    var highlighted = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                .symbolEffect(.variableColor.iterative, isActive: highlighted)
                .foregroundStyle(highlighted ? .white : AppColors.ink)
                .frame(width: 52, height: 52)
                .background(highlighted ? AppColors.accent : AppColors.ink.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
