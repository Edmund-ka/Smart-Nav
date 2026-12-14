// NavigationState.swift
//
// The single source of truth for which phase of a journey Argus is in. The Home screen chooses what to
// show from this value (search bar, route preview card, instruction banner, arrival card), and
// `NavigationManager` is the only object that changes it.
//
// Changes go through `applying(_:)`, a small transition table. An action that does not make sense in
// the current state (for example "route ready" arriving after the user already cancelled) returns the
// state unchanged instead of corrupting it. Keeping the table in one place makes the journey easy to
// explain and to test without a map, GPS or network.
//
//   idle ──search──▶ searching ──select──▶ calculatingRoute ──ok──▶ routePreview ──start──▶ navigating
//                                               │ fail                                     │  ▲     │
//                                               ▼                                 off route│  │ok   │arrive
//                                           failed(msg)                                    ▼  │     ▼
//                                                                                     rerouting   arrived
//   Any state ──end──▶ idle

import Foundation

enum NavigationState: Equatable {
    case idle
    case searching
    case calculatingRoute
    case routePreview
    case navigating
    case rerouting
    case arrived
    case failed(String)

    enum Action: Equatable {
        case beginSearch
        case cancelSearch
        case requestRoute
        case routeReady
        case routeFailed(String)
        case startNavigation
        case beginReroute
        /// A replacement route was applied, or rerouting failed and guidance continues on the old route.
        case rerouteFinished
        case arrive
        case end
    }

    /// Returns the next state, or the current one when the action is not valid here.
    func applying(_ action: Action) -> NavigationState {
        switch (self, action) {
        case (_, .end):
            return .idle
        case (.idle, .beginSearch), (.routePreview, .beginSearch), (.failed, .beginSearch):
            return .searching
        case (.searching, .cancelSearch):
            return .idle
        case (.idle, .requestRoute), (.searching, .requestRoute), (.routePreview, .requestRoute),
            (.failed, .requestRoute), (.calculatingRoute, .requestRoute):
            return .calculatingRoute
        case (.calculatingRoute, .routeReady):
            return .routePreview
        case (.calculatingRoute, .routeFailed(let message)):
            return .failed(message)
        case (.routePreview, .startNavigation):
            return .navigating
        case (.navigating, .beginReroute):
            return .rerouting
        case (.rerouting, .rerouteFinished):
            return .navigating
        case (.navigating, .arrive), (.rerouting, .arrive):
            return .arrived
        default:
            return self
        }
    }

    /// True while GPS should be followed closely and guidance spoken.
    var isGuiding: Bool { self == .navigating || self == .rerouting }
}
