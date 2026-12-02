import SwiftData

extension RideJournal {
    @discardableResult
    func importActivity(_ route: RouteShape, activeSeconds: Double? = nil) throws -> Ride {
        let timed = route.samples.filter { $0.time != nil }
        guard let start = timed.first?.time, let end = timed.last?.time, timed.count >= 2, end > start else {
            throw StrideError("Aktivitas memerlukan waktu mulai dan selesai yang berurutan. Berkas ini dapat disimpan sebagai rute.")
        }
        let ride = Ride(started: start)
        ride.finished = end
        ride.title = route.name
        ride.sportRaw = route.sport.rawValue
        let stats = RouteStats(route.samples)
        ride.meters = stats.meters
        ride.ascentMeters = stats.ascent
        let hr = route.samples.compactMap(\.hr).filter { (25...250).contains($0) }
        if !hr.isEmpty { ride.heartRateTotal = hr.reduce(0,+); ride.heartRateSamples = hr.count }
        for (a,b) in zip(timed, timed.dropFirst()) where a.segment == b.segment {
            guard let first = a.time, let last = b.time else { continue }
            let dt = last.timeIntervalSince(first)
            guard dt >= 0 else { throw StrideError("Waktu titik dalam segmen harus berurutan.") }
            guard dt > 0 else { continue }
            ride.elapsed += dt
            guard dt <= 30 else { continue }
            let speed = a.meters(to: b) / dt
            if speed * 3.6 >= 2.5 {
                ride.moving += dt
                if speed * 3.6 < 120 { ride.maxSpeed = max(ride.maxSpeed ?? 0, speed) }
            }
        }
        if let activeSeconds { ride.elapsed = activeSeconds; ride.moving = min(ride.moving, activeSeconds) }
        try context.transaction {
            context.insert(ride)
            var segment: Int?
            for p in route.samples {
                context.insert(TrackPoint(ride: ride, sample: p, startsSegment: p.segment != segment))
                ride.pointCount += 1
                segment = p.segment
            }
        }
        return ride
    }
}
