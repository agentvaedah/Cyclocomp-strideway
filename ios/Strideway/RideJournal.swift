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
    var timestamp: Date

    init(ride: Ride, step: TrackStep) {
        rideID = ride.id
        sequence = ride.pointCount
        startsSegment = step.startsSegment
        latitude = step.location.coordinate.latitude
        longitude = step.location.coordinate.longitude
        timestamp = step.location.timestamp
    }
}

struct TrackSegment: Identifiable {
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
    private var filter = TrackFilter()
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
        if let ride { path = try path(for: ride) }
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
            context.insert(newRide)
            ride = newRide
        }
        try context.save()
        elapsedAtStart = ride?.elapsed ?? 0
        clockStart = clock
        wallStart = date
        filter = TrackFilter()
    }

    func elapsed(at clock: ContinuousClock.Instant = .now) -> TimeInterval {
        guard let clockStart else { return ride?.elapsed ?? 0 }
        let duration = clockStart.duration(to: clock).components
        return elapsedAtStart + max(0, Double(duration.seconds) + Double(duration.attoseconds) / 1e18)
    }

    func speed(at now: Date = .now) -> Double {
        isRecording ? filter.speed(at: now) : 0
    }

    func append(_ locations: [CLLocation], receivedAt now: Date = .now,
                clock: ContinuousClock.Instant = .now) throws {
        guard let ride, let wallStart, isRecording else { return }
        for fix in locations {
            guard let step = filter.accept(fix, since: wallStart, receivedAt: now) else { continue }
            context.insert(TrackPoint(ride: ride, step: step))
            ride.pointCount += 1
            ride.meters += step.meters
            ride.moving += step.moving
            path.appendPoint(fix.coordinate, startsSegment: step.startsSegment)
        }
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
        }
    }
}
