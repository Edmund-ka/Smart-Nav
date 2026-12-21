import Foundation

/// One tick is one second of sensor time, independent of the player's refresh rate.
struct SimulatedWalk {
    enum Incident: String, CaseIterable {
        case miss = "Miss next turn"
        case depart = "Leave route now"
        case drift = "GPS drift"
        case outage = "Lose GPS"
    }

    private(set) var engine: RouteGuidanceEngine
    private(set) var seconds = 0
    private(set) var position: MapCoordinate
    private(set) var fix: LocationSample?
    private(set) var incident: Incident?
    private(set) var reroutes = 0
    private(set) var events: [String] = []
    private(set) var stalled = false
    private var distance = 0.0
    private var target = 0.0
    private var faultTicks = 0
    private var departureBearing = 0.0
    private var endTicks = 0
    private let pace = 1.4

    init(route: NavigationRoute, destination: NavigationDestination) {
        engine = RouteGuidanceEngine(route: route, destination: destination)
        position = route.coordinates.first ?? destination.coordinate
    }

    var nextTurn: Double? {
        let instruction = engine.route.steps.first { step in
            guard step.maneuverDistance > distance, step.maneuverDistance < engine.route.distance - 12 else {
                return false
            }
            switch step.kind {
            case .turnLeft, .turnRight, .slightLeft, .slightRight, .uTurn: return true
            default: return false
            }
        }?.maneuverDistance
        if let instruction { return instruction }
        // Some MapKit paths bend without providing a separate spoken maneuver.
        let points = engine.route.coordinates
        // Look across rounded corners instead of treating each short line as a separate turn.
        var along = 0.0
        var before = 0
        var after = 0
        for i in points.indices.dropFirst().dropLast() {
            let corner = points[i]
            along += points[i - 1].distance(to: corner)
            guard along > distance, along < engine.route.distance - 12 else { continue }
            while before + 1 < i && points[before + 1].distance(to: corner) >= 10 { before += 1 }
            after = max(after, i + 1)
            while after + 1 < points.count && points[after].distance(to: corner) < 10 { after += 1 }
            guard points[before] != corner, points[after] != corner else { continue }
            let change = abs(points[before].bearing(to: corner) - corner.bearing(to: points[after]))
            if min(change, 360 - change) >= 40 { return along }
        }
        return nil
    }

    var endpointGap: Double {
        engine.route.coordinates.last?.distance(to: engine.destination.coordinate) ?? 0
    }

    var instruction: String {
        if engine.hasArrived && endpointGap > 12 {
            return "End of walking route, \(Int(endpointGap.rounded())) m from the selected pin."
        }
        return engine.currentInstruction
    }

    var status: String {
        if engine.hasArrived { return endpointGap > 12 ? "Route complete" : "Arrived" }
        if engine.isRerouteInFlight { return "Finding a new route…" }
        if stalled { return "Walk stopped · restart to try again" }
        switch incident {
        case .miss where distance < target: return "Skipping turn in \(Int(ceil(target - distance))) m"
        case .miss: return "Missed turn · continuing straight"
        case .depart: return "Walking away from the route"
        case .drift: return "GPS drift · low accuracy"
        case .outage: return "No GPS · walker still moving"
        case nil: return "On route"
        }
    }

    mutating func inject(_ event: Incident) {
        guard incident == nil, !engine.hasArrived, !engine.isRerouteInFlight, !stalled else { return }
        if event == .miss {
            guard let turn = nextTurn else { return }
            target = turn
        } else {
            target = distance
        }
        incident = event
        faultTicks = 0
        log(event.rawValue)
    }

    mutating func log(_ message: String) {
        events.append("\(seconds)s · \(message)")
    }

    mutating func start() -> String {
        let text = engine.startAnnouncement()
        log(text)
        return text
    }

    mutating func advance() -> [RouteGuidanceEngine.Output] {
        guard !engine.hasArrived, !engine.isRerouteInFlight, !stalled else { return [] }
        seconds += 1
        let now = Date(timeIntervalSinceReferenceDate: Double(seconds))
        let route = engine.route
        if (incident == .miss || incident == .depart) && distance >= target {
            if faultTicks == 0 {
                let incoming = MapGeometry.bearing(at: max(0, target - 0.5), on: route.coordinates)
                departureBearing = incoming
                if incident == .depart {
                    // Pick the side with more clearance so a nearby parallel path doesn't mask the test.
                    let candidates = [incoming + 90, incoming - 90, incoming + 180]
                    func clearance(_ angle: Double) -> Double {
                        let probe = offset(position, meters: 35, bearing: angle)
                        return MapGeometry.project(probe, onto: route.coordinates)?.distance ?? 0
                    }
                    departureBearing = candidates.max { clearance($0) < clearance($1) } ?? incoming + 90
                }
                log(status)
            }
            faultTicks += 1
            position = offset(position, meters: pace, bearing: departureBearing)
        } else {
            distance = min(distance + pace, incident == .miss ? target : route.distance)
            position = MapGeometry.coordinate(at: distance, on: route.coordinates) ?? position
        }

        var reported = position
        var accuracy = 5.0
        if incident == .outage || incident == .drift {
            faultTicks += 1
            if faultTicks > 15 {
                incident = nil
                log("GPS restored")
            } else if incident == .outage {
                fix = nil
                return []
            } else {
                let bearing = MapGeometry.bearing(at: distance, on: route.coordinates)
                reported = offset(position, meters: 40, bearing: bearing + 90)
                accuracy = 65
            }
        }

        let sample = LocationSample(coordinate: reported, horizontalAccuracy: accuracy, timestamp: now)
        fix = sample
        var outputs = engine.process(sample, now: now)
        if engine.hasArrived && endpointGap > 12 {
            outputs = outputs.map {
                if case .speak = $0 { return .speak(instruction) }
                return $0
            }
        }
        for output in outputs {
            switch output {
            case .speak(let text): log(text)
            case .offRoute: log("Departure confirmed")
            case .backOnRoute: log("Route rejoined")
            case .requestReroute: log("Requested walking directions from simulated position")
            case .arrived: log("Arrival confirmed")
            }
        }
        if distance >= route.distance { endTicks += 1 }
        // A shallow turn can run alongside another path. Never manufacture a departure or loop forever.
        if !engine.hasArrived && !engine.isRerouteInFlight && (faultTicks >= 90 || endTicks >= 10) {
            stalled = true
            log("No confirmed departure or arrival. Restart and try a different scenario.")
        }
        return outputs
    }

    mutating func replaceRoute(_ route: NavigationRoute) -> String {
        engine.applyReroute(route)
        reroutes += 1
        distance = 0
        incident = nil
        faultTicks = 0
        endTicks = 0
        if let first = route.coordinates.first {
            let gap = first.distance(to: position)
            if gap > 5 { log("MapKit snapped the new route start \(Int(gap.rounded())) m from the walker.") }
            position = first
        }
        fix = nil
        let text = engine.rerouteAnnouncement()
        log(text)
        return text
    }

    private func offset(_ point: MapCoordinate, meters: Double, bearing: Double) -> MapCoordinate {
        let radians = Double.pi / 180
        let angle = bearing * radians
        let arc = meters / 6_371_000
        let lat = point.latitude * radians
        let next = asin(sin(lat) * cos(arc) + cos(lat) * sin(arc) * cos(angle))
        let delta = atan2(sin(angle) * sin(arc) * cos(lat), cos(arc) - sin(lat) * sin(next))
        let longitude = (point.longitude + delta / radians + 540).truncatingRemainder(dividingBy: 360) - 180
        return MapCoordinate(latitude: next / radians, longitude: longitude)
    }
}
