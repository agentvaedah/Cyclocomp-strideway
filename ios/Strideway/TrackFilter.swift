import CoreLocation

struct TrackStep {
    let location: CLLocation
    let startsSegment: Bool
    var meters = 0.0
    var moving = 0.0
}

/// A new filter starts each recording interval. A long loss of GPS also splits the polyline.
struct TrackFilter {
    private var anchor: CLLocation?
    private var lastFix: CLLocation?
    private(set) var peakSpeed: Double?
    private var metersPerSecond = 0.0 {
        didSet { peakSpeed = max(peakSpeed ?? 0, metersPerSecond) }
    }

    func speed(at date: Date) -> Double {
        guard let lastFix, date.timeIntervalSince(lastFix.timestamp) <= 10 else { return 0 }
        return metersPerSecond
    }

    mutating func accept(_ fix: CLLocation, since start: Date, receivedAt now: Date) -> TrackStep? {
        let age = now.timeIntervalSince(fix.timestamp)
        guard CLLocationCoordinate2DIsValid(fix.coordinate), (0...50).contains(fix.horizontalAccuracy),
              fix.timestamp >= start, (0...30).contains(age),
              lastFix.map({ fix.timestamp > $0.timestamp }) ?? true else { return nil }

        let last = lastFix
        lastFix = fix
        let gap = last.map { fix.timestamp.timeIntervalSince($0.timestamp) }
        var inferred = 0.0
        if let last, let gap, gap <= 20 {
            inferred = fix.distance(from: last) / gap
            guard inferred <= 45 else {
                // Keep only the observation for pairwise validation. The next credible pair
                // must begin a new segment, never a straight line to the pre-jump anchor.
                anchor = nil
                metersPerSecond = 0
                return nil
            }
        }
        guard let previous = anchor, let gap, gap <= 20 else {
            anchor = fix
            metersPerSecond = max(0, fix.speed)
            return TrackStep(location: fix, startsSegment: true)
        }

        let dt = fix.timestamp.timeIntervalSince(previous.timestamp)
        let distance = fix.distance(from: previous)
        guard distance >= max(3, min(fix.horizontalAccuracy, previous.horizontalAccuracy) / 2) else {
            metersPerSecond = max(0, fix.speed)
            return TrackStep(location: fix, startsSegment: false)
        }
        anchor = fix
        let speed = fix.speed >= 0 ? fix.speed : inferred
        metersPerSecond = speed
        return TrackStep(location: fix, startsSegment: false, meters: distance,
                         moving: speed >= 0.8 ? min(dt, distance / max(speed, 0.8)) : 0)
    }
}
