import MapKit

struct SessionPlan: Codable {
    var sport: Sport = .ride
    var route: RouteShape?
    var budget: EventBudget?
    var workout: Workout?
}

/// Projects onto actual polyline legs. Gaps between imported segments have no distance.
struct RouteMatcher {
    private struct Leg {
        let a: MKMapPoint
        let dx: Double, dy: Double, square: Double
        let start: Double, length: Double
    }
    private var legs: [Leg] = []
    let total: Double

    init(_ points: [GeoSample]) {
        var distance = 0.0
        for (a, b) in zip(points, points.dropFirst()) where a.segment == b.segment {
            let first = MKMapPoint(a.coordinate), last = MKMapPoint(b.coordinate)
            let dx = last.x - first.x, dy = last.y - first.y
            let length = a.meters(to: b)
            guard length > 0 else { continue }
            legs.append(Leg(a: first, dx: dx, dy: dy, square: dx * dx + dy * dy, start: distance, length: length))
            distance += length
        }
        total = distance
    }

    func match(_ location: CLLocationCoordinate2D, near previous: Double?, traveled: Double = 0) -> (along: Double, away: Double)? {
        let p = MKMapPoint(location)
        let scale = MKMetersPerMapPointAtLatitude(location.latitude)
        // At a shared road, prefer the leg reached by advancing the measured travel distance.
        let expected = previous.map { $0 + traveled } ?? 0
        var best: (along: Double, away: Double)?
        for leg in legs {
            let x = p.x - leg.a.x, y = p.y - leg.a.y
            let t = min(1, max(0, (x * leg.dx + y * leg.dy) / leg.square))
            let away = hypot(x - t * leg.dx, y - t * leg.dy) * scale
            let along = leg.start + leg.length * t
            if let b = best {
                if away > b.away + 2 { continue }
                if abs(away - b.away) <= 2,
                   abs(along - expected) >= abs(b.along - expected) { continue }
            }
            best = (along, away)
        }
        return best
    }
}
