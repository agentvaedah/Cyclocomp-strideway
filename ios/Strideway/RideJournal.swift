import CoreLocation
import Observation
import SwiftData

@Model
final class Ride: Identifiable {
    @Attribute(.unique) var id: UUID
    var started: Date
    var finished: Date?
    var meters = 0.0
    var moving = 0.0
    var elapsed = 0.0
    var pointCount = 0
    var title: String?
    var sportRaw: String?
    @Attribute(.externalStorage) var planData: Data?
    var workoutID: UUID?
    var alongRoute: Double?
    var awayFromRoute: Double?
    var lastAltitude: Double?
    var altitudeAnchor: Double?
    var ascentMeters: Double?
    var maxSpeed: Double?
    var heartRateTotal: Int?
    var heartRateSamples: Int?
    var note: String?
    /// Android per-activity map privacy, kept so a transferred activity stays hidden.
    var hideStart: Int?
    var hideEnd: Int?
    var hideMap: Bool?
    var hidesTrack: Bool { hideMap == true || (hideStart ?? 0) > 0 || (hideEnd ?? 0) > 0 }
    var averageHR: Double? {
        guard let total = heartRateTotal, let n = heartRateSamples, n > 0 else { return nil }
        return Double(total) / Double(n)
    }
    var sport: Sport { sportRaw.flatMap(Sport.init(rawValue:)) ?? .ride }
    var averageSpeedKMH: Double { moving > 0 ? meters / moving * 3.6 : 0 }
    var displayName: String { title ?? (sport == .ride ? "Perjalanan sepeda" : "Aktivitas lari") }

    init(started: Date) {
        self.id = UUID()
        self.started = started
    }
}

@Model
final class TrackPoint {
    var rideID: UUID
    var sequence: Int
    var startsSegment: Bool
    var latitude: Double
    var longitude: Double
    var timestamp: Date?
    var heartRate: Int?
    var cadence: Int?
    var power: Int?
    var altitude: Double?

    init(ride: Ride, sample: GeoSample, startsSegment: Bool) {
        rideID = ride.id
        sequence = ride.pointCount
        self.startsSegment = startsSegment
        latitude = sample.latitude
        longitude = sample.longitude
        timestamp = sample.time
        altitude = sample.altitude
        heartRate = sample.hr
        cadence = sample.cadence
        power = sample.power
    }

    init(ride: Ride, step: TrackStep) {
        rideID = ride.id
        sequence = ride.pointCount
        startsSegment = step.startsSegment
        latitude = step.location.coordinate.latitude
        longitude = step.location.coordinate.longitude
        timestamp = step.location.timestamp
        altitude = step.location.verticalAccuracy >= 0 && step.location.verticalAccuracy <= 25
            ? step.location.altitude : nil
    }
}

struct TrackSegment: Identifiable, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.coordinates.elementsEqual(rhs.coordinates) {
            $0.latitude == $1.latitude && $0.longitude == $1.longitude
        }
    }

    let id: Int
    var coordinates: [CLLocationCoordinate2D]
}

extension Array where Element == TrackSegment {
    mutating func appendPoint(_ coordinate: CLLocationCoordinate2D, startsSegment: Bool) {
        if startsSegment || isEmpty {
            append(TrackSegment(id: count, coordinates: [coordinate]))
        } else {
            self[count - 1].coordinates.append(coordinate)
        }
    }
}

/// The durable boundary is one ModelContext save: points and their totals commit together.
/// Only the elapsed value at that boundary survives a process termination.
@MainActor @Observable
final class RideJournal {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    private(set) var ride: Ride?
    private(set) var path: [TrackSegment] = []
    private(set) var plan = SessionPlan()
    private(set) var planRevision = UUID()
    private(set) var guidance: TurnGuidance?
    private(set) var announcement: String?
    private(set) var navigationFix: CLLocation?
    private(set) var matcher: RouteMatcher?
    private(set) var plannedPath: [TrackSegment] = []
    private var filter = TrackFilter()
    private var heightCounter = ElevationGain()
    private var wallStart: Date?
    private var clockStart: ContinuousClock.Instant?
    private var elapsedAtStart = 0.0
    var isRecording: Bool { clockStart != nil }

    init(container: ModelContainer) throws {
        self.container = container
        context.autosaveEnabled = false
        var draft = FetchDescriptor<Ride>(predicate: #Predicate { $0.finished == nil })
        draft.fetchLimit = 1
        ride = try context.fetch(draft).first
        if let ride {
            path = try path(for: ride)
            if let data = ride.planData { try configure(JSONDecoder().decode(SessionPlan.self, from: data), restoring: true) }
        }
    }

    func configure(_ next: SessionPlan, restoring: Bool = false) throws {
        guard restoring || ride == nil else { throw StrideError("Simpan sesi yang sedang berjalan sebelum mengganti pilihan.") }
        navigationFix = nil
        plan = next
        plannedPath = next.route?.sections ?? []
        planRevision = UUID()
        guidance = next.route.map(TurnGuidance.init)
        matcher = next.route.map { RouteMatcher($0.samples) }
    }

    func reroute(_ route: RouteShape) throws {
        guard isRecording, let ride, let previous = plan.route else { return }
        var next = plan, replacement = route
        replacement.name = previous.name
        next.route = replacement
        let data = try JSONEncoder().encode(next)
        try context.transaction {
            ride.planData = data
            ride.alongRoute = 0
            ride.awayFromRoute = nil
        }
        try configure(next, restoring: true)
    }

    /// Attaches, replaces or removes the followed route without interrupting the open session.
    func follow(_ route: RouteShape?, budget: EventBudget?) throws {
        guard let ride else { return }
        var next = plan
        next.route = route
        next.budget = route == nil ? nil : budget
        let data = try JSONEncoder().encode(next)
        try context.transaction {
            ride.planData = data
            ride.alongRoute = nil
            ride.awayFromRoute = nil
        }
        try configure(next, restoring: true)
    }

    func discard() throws {
        guard let ride else { return }
        stopClock()
        let id = ride.id
        try context.delete(model: TrackPoint.self, where: #Predicate { $0.rideID == id })
        context.delete(ride)
        try context.save()
        self.ride = nil
        path = []
        try configure(SessionPlan(sport: plan.sport))
    }

    func samples(for ride: Ride) throws -> [GeoSample] {
        let id = ride.id
        let query = FetchDescriptor<TrackPoint>(predicate: #Predicate { $0.rideID == id },
                                                sortBy: [SortDescriptor(\.sequence)])
        var section = 0
        return try context.fetch(query).map { p in
            if p.startsSegment { section += 1 }
            return GeoSample(latitude: p.latitude, longitude: p.longitude, altitude: p.altitude,
                             time: p.timestamp, hr: p.heartRate, cadence: p.cadence, power: p.power, segment: section)
        }
    }

    func visibleSamples(for ride: Ride, zone: Data) throws -> [GeoSample] {
        guard ride.hideMap != true else { return [] }
        var points = try samples(for: ride)
        points = PrivacyZone.decode(zone)?.trim(points) ?? points
        // As on Android, the extra metres are hidden beyond what the Privacy Zone already removed.
        if ride.hidesTrack {
            // Android measures straight across gaps, including the one a Privacy Zone leaves mid-activity.
            var along = [0.0]
            for (a, b) in zip(points, points.dropFirst()) { along.append(along.last! + a.meters(to: b)) }
            let from = Double(ride.hideStart ?? 0), to = (along.last ?? 0) - Double(ride.hideEnd ?? 0)
            points = from >= to ? [] : zip(points, along).filter { $0.1 >= from - 1e-3 && $0.1 <= to + 1e-3 }.map(\.0)
        }
        return points
    }

    func visiblePath(for ride: Ride, zone: Data) throws -> [TrackSegment] {
        if zone.isEmpty && !ride.hidesTrack { return try path(for: ride) }
        return try RouteShape(name: "", sport: ride.sport, samples: visibleSamples(for: ride, zone: zone), stops: [], source: "").sections
    }

    func path(for ride: Ride) throws -> [TrackSegment] {
        let id = ride.id
        let query = FetchDescriptor<TrackPoint>(predicate: #Predicate { $0.rideID == id },
                                                sortBy: [SortDescriptor(\.sequence)])
        var segments: [TrackSegment] = []
        for p in try context.fetch(query) {
            segments.appendPoint(.init(latitude: p.latitude, longitude: p.longitude), startsSegment: p.startsSegment)
        }
        return segments
    }

    func begin(at date: Date = .now, clock: ContinuousClock.Instant = .now) throws {
        guard !isRecording else { return }
        if ride == nil {
            let newRide = Ride(started: date)
            newRide.sportRaw = plan.sport.rawValue
            newRide.title = plan.workout?.title ?? plan.route?.name
            newRide.planData = try JSONEncoder().encode(plan)
            newRide.workoutID = plan.workout?.id
            context.insert(newRide)
            ride = newRide
        }
        try context.save()
        elapsedAtStart = ride?.elapsed ?? 0
        clockStart = clock
        wallStart = date
        filter = TrackFilter()
        guidance?.resetFix()
    }

    func elapsed(at clock: ContinuousClock.Instant = .now) -> TimeInterval {
        guard let clockStart else { return ride?.elapsed ?? 0 }
        let duration = clockStart.duration(to: clock).components
        return elapsedAtStart + max(0, Double(duration.seconds) + Double(duration.attoseconds) / 1e18)
    }

    func speed(at now: Date = .now) -> Double {
        isRecording ? filter.speed(at: now) : 0
    }

    func append(_ locations: [CLLocation], sensors: CyclingSensors? = nil, receivedAt now: Date = .now,
                clock: ContinuousClock.Instant = .now) throws {
        guard let ride, let wallStart, isRecording else { return }
        announcement = nil
        for fix in locations {
            guard let step = filter.accept(fix, since: wallStart, receivedAt: now) else { continue }
            if let match = matcher?.match(fix.coordinate, near: ride.alongRoute, traveled: step.meters) {
                navigationFix = fix
                ride.awayFromRoute = match.away
                if match.away <= 50 { ride.alongRoute = match.along }
                if step.startsSegment { guidance?.resetFix() }
                if let words = guidance?.update(along: match.along, away: match.away, at: fix.timestamp) {
                    announcement = words
                }
            }
            guard step.startsSegment || step.meters > 0 else { continue }
            let point = TrackPoint(ride: ride, step: step)
            point.heartRate = sensors?.value("hr", at: fix.timestamp).map(Int.init)
            point.cadence = sensors?.value("cadence", at: fix.timestamp).map(Int.init)
            point.power = sensors?.value("power", at: fix.timestamp).map(Int.init)
            if let hr = point.heartRate {
                ride.heartRateTotal = (ride.heartRateTotal ?? 0) + hr
                ride.heartRateSamples = (ride.heartRateSamples ?? 0) + 1
            }
            context.insert(point)
            ride.lastAltitude = point.altitude
            if step.startsSegment { heightCounter.resetWindow() }
            if let h = point.altitude {
                let before = heightCounter.gain
                heightCounter.add(distance: ride.meters + step.meters, height: h)
                ride.ascentMeters = (ride.ascentMeters ?? 0) + (heightCounter.gain - before)
            }
            ride.pointCount += 1
            ride.meters += step.meters
            ride.moving += step.moving
            path.appendPoint(fix.coordinate, startsSegment: step.startsSegment)
        }
        if let peak = filter.peakSpeed { ride.maxSpeed = max(ride.maxSpeed ?? 0, peak) }
        try checkpoint(at: clock)
    }

    func checkpoint(at clock: ContinuousClock.Instant = .now) throws {
        if isRecording { ride?.elapsed = elapsed(at: clock) }
        if context.hasChanges { try context.save() }
    }

    func stopClock(at clock: ContinuousClock.Instant = .now) {
        guard isRecording else { return }
        ride?.elapsed = elapsed(at: clock)
        clockStart = nil
        wallStart = nil
    }

    func finish(at date: Date = .now) throws {
        stopClock()
        ride?.finished = date
        try savePending()
    }

    func savePending() throws {
        try context.save()
        if ride?.finished != nil {
            ride = nil
            path = []
            try configure(SessionPlan(sport: plan.sport))
        }
    }
}
