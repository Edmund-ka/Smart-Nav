// MapGeometry.swift
//
// This file contains the geographic math that the rest of Argus depends on. Map positions are stored
// as latitude and longitude in degrees, but distances on the ground must be in metres, and a degree of
// longitude gets shorter the further you are from the equator. `MapCoordinate` therefore uses the
// haversine formula to measure the distance between two points on a sphere the size of the Earth, and
// a great-circle formula to find the compass bearing from one point to another. `MapGeometry` works
// with whole paths (polylines): it measures their length, finds a point a given distance along them,
// cuts out a slice between two distances, and, most importantly, "projects" a GPS reading onto the
// route. Projection finds the closest point on the route to where the phone thinks it is, which tells
// the guidance code how far along the route the walker is and how far they have drifted off it.

import Foundation

/// Geographic storage stays in latitude/longitude; calculations below explicitly use metres.
struct MapCoordinate: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    // A coordinate is valid if both numbers are real (not NaN/infinity) and inside the legal ranges.
    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
    }

    /// Haversine distance on a spherical Earth. Suitable for the campus-scale baseline.
    // Formula: a = sin²(Δlat/2) + cos(lat1)·cos(lat2)·sin²(Δlon/2); distance = 2R·asin(√a),
    // where R = 6,371,000 m is the Earth's mean radius. Angles must be in radians, hence `radians`.
    func distance(to other: Self) -> Double {
        let radians = Double.pi / 180  // Multiply degrees by this to get radians.
        let a =
            pow(sin((other.latitude - latitude) * radians / 2), 2)
            + cos(latitude * radians) * cos(other.latitude * radians)
            * pow(sin((other.longitude - longitude) * radians / 2), 2)
        // `min(1, max(0, a))` clamps tiny rounding errors so `sqrt`/`asin` never get an invalid input.
        return 6_371_000 * 2 * asin(sqrt(min(1, max(0, a))))
    }

    /// Initial great-circle bearing in degrees clockwise from north.
    // 0° = north, 90° = east, 180° = south, 270° = west. Used to work out turn directions.
    func bearing(to other: Self) -> Double {
        let radians = Double.pi / 180
        let y = sin((other.longitude - longitude) * radians) * cos(other.latitude * radians)
        let x =
            cos(latitude * radians) * sin(other.latitude * radians)
            - sin(latitude * radians) * cos(other.latitude * radians) * cos((other.longitude - longitude) * radians)
        // `atan2` returns -180...180 degrees; convert negative results to the 0...360 range.
        let degrees = atan2(y, x) / radians
        return degrees < 0 ? degrees + 360 : degrees
    }
}

// The result of snapping a point onto a path.
struct PathProjection {
    let coordinate: MapCoordinate  // The closest point on the path.
    let distance: Double  // How far (metres) the original point is from the path: the off-route distance.
    let progress: Double  // How far (metres) along the path the closest point is, measured from the start.
    let segment: Int  // Index of the straight piece of the path the closest point lies on.
}

/// Small local tangent-plane calculations avoid treating longitude degrees as metres.
enum MapGeometry {
    // Total length of a polyline: the sum of the distances between each pair of consecutive points.
    // `zip(points, points.dropFirst())` pairs point 0 with 1, 1 with 2, and so on.
    static func length(_ points: [MapCoordinate]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    // Convenience version that searches the whole path.
    static func project(_ point: MapCoordinate, onto path: [MapCoordinate]) -> PathProjection? {
        project(point, onto: path, within: nil)
    }

    /// Windowed map matching: only the part of the path between `range` metres is considered.
    /// Restricting the search to where the walker could plausibly be prevents jumps between
    /// distant parts of a route that happen to lie near each other.
    static func project(
        _ point: MapCoordinate, onto path: [MapCoordinate], within range: ClosedRange<Double>?
    ) -> PathProjection? {
        var nearest: PathProjection?
        var cumulative = 0.0  // Distance from the path start to the beginning of the current segment.
        // Look at each straight segment A→B of the path in turn.
        for index in 0..<max(0, path.count - 1) {
            let a = path[index]
            let b = path[index + 1]
            let length = a.distance(to: b)
            // `defer` runs at the end of each loop pass (including `continue`), so the running total
            // always advances past this segment.
            defer { cumulative += length }
            // Convert degrees into local x/y metres with A as the origin. One degree of latitude is
            // about R·π/180 metres everywhere; a degree of longitude is that times cos(latitude).
            // Over a few hundred metres this flat approximation is very accurate.
            let scaleY = 6_371_000 * Double.pi / 180
            let scaleX = scaleY * cos(a.latitude * Double.pi / 180)
            let bx = (b.longitude - a.longitude) * scaleX
            let by = (b.latitude - a.latitude) * scaleY
            let px = (point.longitude - a.longitude) * scaleX
            let py = (point.latitude - a.latitude) * scaleY
            let squared = bx * bx + by * by  // |B-A|², the squared segment length.
            guard squared > 0 else { continue }  // Skip zero-length segments (two identical points).
            // Q = A + t(B-A), t = clamp(((P-A)·(B-A))/|B-A|², 0, 1).
            // P is the observation; Q is its closest point on this finite walkway segment.
            var lower = 0.0
            var upper = 1.0
            if let range, length > 0 {
                // Skip segments completely outside the allowed window...
                if cumulative > range.upperBound || cumulative + length < range.lowerBound { continue }
                // ...and for a segment partly inside it, narrow t so Q stays inside the window.
                lower = max(0, (range.lowerBound - cumulative) / length)
                upper = min(1, (range.upperBound - cumulative) / length)
            }
            // The dot product gives the fraction along the segment of the perpendicular foot; clamping
            // keeps Q on the segment (or window) rather than on the infinite line through it.
            let t = min(upper, max(lower, (px * bx + py * by) / squared))
            // Interpolate back to latitude/longitude for the closest point Q.
            let q = MapCoordinate(
                latitude: a.latitude + t * (b.latitude - a.latitude),
                longitude: a.longitude + t * (b.longitude - a.longitude))
            let candidate = PathProjection(
                coordinate: q, distance: point.distance(to: q),
                progress: cumulative + t * length, segment: index)
            // Keep whichever segment's closest point is nearest to the observation.
            if nearest == nil || candidate.distance < nearest!.distance { nearest = candidate }
        }
        return nearest
    }

    /// The part of a path between two distances, used to draw travelled and remaining route lines.
    static func slice(_ path: [MapCoordinate], from start: Double, to end: Double) -> [MapCoordinate] {
        // Find the exact points at `start` and `end` metres; return empty if the request is invalid.
        guard path.count > 1, end > start, let first = coordinate(at: start, on: path),
            let last = coordinate(at: end, on: path)
        else { return [] }
        var result = [first]
        var cumulative = 0.0
        // Keep every original corner point that lies strictly between `start` and `end`.
        for (a, b) in zip(path, path.dropFirst()) {
            cumulative += a.distance(to: b)
            if cumulative > start && cumulative < end { result.append(b) }
        }
        result.append(last)
        return result
    }

    /// Compass bearing (degrees clockwise from north) of the path at a distance along it.
    static func bearing(at meters: Double, on path: [MapCoordinate]) -> Double {
        guard path.count > 1 else { return 0 }
        var cumulative = 0.0
        // Walk the segments until we reach the one containing `meters`, and return its direction.
        for (a, b) in zip(path, path.dropFirst()) {
            let length = a.distance(to: b)
            if meters < cumulative + length { return a.bearing(to: b) }
            cumulative += length
        }
        // Past the end: use the direction of the last segment.
        return path[path.count - 2].bearing(to: path[path.count - 1])
    }

    // The point that lies `meters` along the path from its start (linear interpolation within a segment).
    static func coordinate(at meters: Double, on path: [MapCoordinate]) -> MapCoordinate? {
        guard let first = path.first else { return nil }
        if meters <= 0 { return first }
        var remaining = meters
        for (a, b) in zip(path, path.dropFirst()) {
            let length = a.distance(to: b)
            if remaining <= length, length > 0 {
                // The target lies on this segment, a fraction `t` of the way from A to B.
                let t = remaining / length
                return MapCoordinate(
                    latitude: a.latitude + t * (b.latitude - a.latitude),
                    longitude: a.longitude + t * (b.longitude - a.longitude))
            }
            remaining -= length
        }
        // Asked for a distance beyond the end of the path: return the final point.
        return path.last
    }
}
