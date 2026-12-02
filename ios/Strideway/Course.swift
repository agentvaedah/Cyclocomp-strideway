import CoreLocation
import SwiftData

enum Sport: String, Codable, CaseIterable, Identifiable {
    case ride, run
    var id: Self { self }
    var title: String { self == .ride ? "Sepeda" : "Lari" }
    var icon: String { self == .ride ? "bicycle" : "figure.run" }
}

struct GeoSample: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?
    var time: Date?
    var hr: Int?
    var cadence: Int?
    var power: Int?
    var segment = 0
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    func meters(to other: GeoSample) -> Double {
        let radians = Double.pi / 180
        let a = latitude * radians, b = other.latitude * radians
        let dLat = sin((b - a) / 2)
        let dLon = sin((other.longitude - longitude) * radians / 2)
        return 2 * 6_371_008.8 * asin(sqrt(min(1, max(0, dLat*dLat + cos(a)*cos(b)*dLon*dLon))))
    }
}

struct RouteShape: Codable {
    var name: String
    var sport: Sport
    var samples: [GeoSample]
    var stops: [GeoSample]
    var source: String
    var pavedFraction: Double?
    var turns: [RouteTurn]?
    var activities: [FileActivity]?

    var sections: [TrackSegment] {
        var result: [TrackSegment] = []
        var previous: Int?
        for sample in samples {
            result.appendPoint(sample.coordinate, startsSegment: sample.segment != previous)
            previous = sample.segment
        }
        return result
    }
}

struct EventBudget: Codable, Equatable {
    var limitMinutes: Int
    var stopMinutes: Int
    var speedKMH: Double
    var isValid: Bool {
        (1...59999).contains(limitMinutes) && (0..<limitMinutes).contains(stopMinutes) &&
        speedKMH.isFinite && (0.1...200).contains(speedKMH)
    }
    func estimate(meters: Double) -> Double { meters / (speedKMH / 3.6) + Double(stopMinutes * 60) }
}

struct ProfileSample: Identifiable {
    let id: Int
    let kilometers: Double
    let height: Double
    let section: Int
}

struct RouteStats {
    let meters: Double
    let ascent: Double?
    let elevation: [ProfileSample]
    let trackedSeconds: Double?
    let cumulative: [Double]

    init(_ points: [GeoSample]) {
        var distance = 0.0, seconds = 0.0
        var counter = ElevationGain()
        var distances: [Double] = []
        var profile: [ProfileSample] = []
        var hasHeightPair = false, hasTimePair = false, completeHeights = true
        var section = 0
        for (i, p) in points.enumerated() {
            let same = i > 0 && points[i - 1].segment == p.segment
            if same {
                let last = points[i - 1]
                distance += last.meters(to: p)
                if let a = last.time, let b = p.time, b > a {
                    seconds += b.timeIntervalSince(a)
                    hasTimePair = true
                }
                if last.altitude != nil && p.altitude != nil { hasHeightPair = true }
            } else { counter.resetWindow(); section += 1 }
            distances.append(distance)
            if let height = p.altitude {
                counter.add(distance: distance, height: height)
                profile.append(.init(id: i, kilometers: distance / 1000, height: height, section: section))
            } else { completeHeights = false; section += 1 }
        }
        meters = distance
        ascent = completeHeights && hasHeightPair ? counter.gain : nil
        elevation = profile
        trackedSeconds = hasTimePair ? seconds : nil
        cumulative = distances
    }
}

@Model
final class SavedCourse: Identifiable {
    @Attribute(.unique) var id: UUID
    var name: String
    var created: Date
    var meters: Double
    var ascent: Double?
    var sportRaw: String
    @Attribute(.externalStorage) var geometry: Data
    var cutoffMinutes: Int?
    var breakMinutes: Int?
    var speedKMH: Double?

    init(shape: RouteShape, budget: EventBudget? = nil) throws {
        id = UUID()
        name = shape.name
        created = .now
        let stats = RouteStats(shape.samples)
        meters = stats.meters
        ascent = stats.ascent
        sportRaw = shape.sport.rawValue
        geometry = try JSONEncoder().encode(shape)
        setBudget(budget)
    }

    var budget: EventBudget? {
        guard let cutoffMinutes, let breakMinutes, let speedKMH else { return nil }
        return .init(limitMinutes: cutoffMinutes, stopMinutes: breakMinutes, speedKMH: speedKMH)
    }
    func setBudget(_ budget: EventBudget?) {
        cutoffMinutes = budget?.limitMinutes
        breakMinutes = budget?.stopMinutes
        speedKMH = budget?.speedKMH
    }
    func read() throws -> RouteShape { try JSONDecoder().decode(RouteShape.self, from: geometry) }
}

struct StrideError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

extension RideFormat {
    static func km(_ meters: Double) -> String { number(meters / 1000, digits: 2) + " km" }
    static func ascent(_ value: Double?) -> String {
        value.map { number($0, digits: 0) + " m" } ?? "Belum diketahui"
    }
}
