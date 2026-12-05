import CoreLocation
import SwiftData
import XCTest
@testable import Strideway

@MainActor
final class BackupTests: XCTestCase {
    private func store() throws -> RideJournal {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try RideJournal(container: ModelContainer(for: Ride.self, TrackPoint.self, SavedCourse.self, BikePart.self,
                                                         BikeService.self, configurations: config))
    }
    private func defaults() -> UserDefaults {
        let name = "backup-" + UUID().uuidString
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    // The JSON Android 0.6.0 writes with encodeDefaults, including keys the iPhone does not model.
    private let android = """
    {"format":"strideway-backup","version":2,"createdMs":1700000000000,
     "profile":{"gender":"FEMALE","heightCm":162.5,"weightKg":54.0,"age":31,"hrMax":188,"hrRest":52,"ftpWatts":210,
                "bikeWeightKg":8.2,"name":"Uci","bikeType":"GRAVEL","bikeName":"Strattos","bio":"Bromo KOM"},
     "privacy":{"enabled":true,"lat":-6.2,"lon":106.8,"radiusM":400.0},"wheelCircumferenceM":2.096,
     "activities":[{"id":7,"sport":"RIDE","name":"Gowes pagi","startMs":1700000000000,"elapsedMs":600000,"movingMs":480000,
       "distanceM":3000.0,"elevationGainM":25.0,"maxElevationM":40.0,"calories":120.0,"avgHr":141,"maxHr":160,
       "avgSpeedKmh":22.5,"maxSpeedKmh":36.0,"avgPower":null,"trimp":10.0,"trimpEstimated":false,"polyline":"",
       "source":"record","syncState":0,"description":"Catatan","hideStartM":40,"hideEndM":0,"hideMap":false,"effortsVersion":1,
       "statsVersion":3,"recordingCheckpoint":null},
      {"id":8,"sport":"RUN","name":"Terputus","startMs":1700000900000,"elapsedMs":0}],
     "points":[{"id":1,"activityId":7,"timeMs":1700000000000,"lat":-6.175,"lon":106.8249,"ele":12.0,"speedMps":5.0,"hr":140,
                "cadence":80,"power":null,"interpolated":false,"leg":0},
               {"id":2,"activityId":7,"timeMs":1700000010000,"lat":-6.1745,"lon":106.8249,"ele":13.0,"leg":0},
               {"id":3,"activityId":7,"timeMs":1700000300000,"lat":-6.17,"lon":106.8249,"leg":1},
               {"id":4,"activityId":8,"timeMs":1700000900000,"lat":-6.1,"lon":106.8}],
     "routes":[{"id":3,"name":"Event Sentul","source":"planned","createdMs":1690000000000,"distanceM":1000.0,"elevationGainM":5.0,
                "polyline":"","prompt":null,"eventCutoff":{"limitMin":360,"stopMin":30,"speedKmh":20.0}}],
     "routePoints":[{"id":1,"routeId":3,"seq":1,"lat":-6.17,"lon":106.82,"ele":20.0},{"id":2,"routeId":3,"seq":0,"lat":-6.18,"lon":106.82,"ele":15.0}],
     "sensors":[{"address":"AA:BB","name":"HRM","kind":"HR","autoConnect":true}],
     "places":[{"id":1,"name":"Rumah","lat":-6.2,"lon":106.8,"createdMs":1}],
     "components":[{"id":4,"type":"CHAIN","label":"Rantai","installMs":1690000000000,"kmAtInstall":120.0,"serviceIntervalKm":3000.0,"active":true},
       {"id":5,"type":"TIRES","label":"Ban lama","installMs":1680000000000,"kmAtInstall":0.0,"serviceIntervalKm":4000.0,"active":false}],
     "componentEvents":[{"id":1,"componentId":4,"kind":"REPLACED","atMs":1695000000000,"note":"KMC X11"},
       {"id":2,"componentId":5,"kind":"SERVICED","atMs":1685000000000,"note":"Tambal"}]}
    """

    func testAndroidBackupRestoresAndExportsFileAndroidCanRead() throws {
        let journal = try store(), prefs = defaults()
        try journal.begin()
        XCTAssertThrowsError(try journal.restore(Data(android.utf8), defaults: prefs))
        try journal.discard()
        XCTAssertThrowsError(try journal.restore(Data("{\"format\":\"lain\"}".utf8), defaults: prefs))

        let restored = try journal.restore(Data(android.utf8), defaults: prefs)
        XCTAssertEqual(restored.activities, 1)
        XCTAssertEqual(restored.routes, 1)
        let ride = try XCTUnwrap(journal.context.fetch(FetchDescriptor<Ride>()).first)
        XCTAssertEqual(ride.displayName, "Gowes pagi")
        XCTAssertEqual(ride.averageSpeedKMH, 22.5, accuracy: 0.01)
        XCTAssertEqual(try journal.path(for: ride).map(\.coordinates.count), [2, 1])
        let course = try XCTUnwrap(journal.context.fetch(FetchDescriptor<SavedCourse>()).first)
        XCTAssertEqual(course.budget?.limitMinutes, 360)
        // The first 40 m stay hidden as on Android, even without a Privacy Zone.
        XCTAssertEqual(try journal.visibleSamples(for: ride, zone: Data()).count, 2)
        XCTAssertEqual(try journal.visiblePath(for: ride, zone: Data()).map(\.coordinates.count), [1, 1])
        XCTAssertEqual(try journal.context.fetchCount(FetchDescriptor<BikePart>()), 1)
        XCTAssertEqual(try course.read().samples.first?.latitude, -6.18)
        XCTAssertEqual(try journal.context.fetch(FetchDescriptor<BikePart>()).first?.events.count, 1)
        XCTAssertEqual(prefs.integer(forKey: "athlete.ftp"), 210)
        XCTAssertEqual(prefs.double(forKey: "athlete.weight"), 54)
        XCTAssertTrue(prefs.bool(forKey: "athlete.female"))

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: journal.backup(defaults: prefs).data) as? [String: Any])
        XCTAssertEqual(json["format"] as? String, "strideway-backup")
        let profile = try XCTUnwrap(json["profile"] as? [String: Any])
        XCTAssertEqual(profile["gender"] as? String, "FEMALE")
        XCTAssertEqual(profile["bikeType"] as? String, "GRAVEL")
        let activity = try XCTUnwrap((json["activities"] as? [[String: Any]])?.first)
        XCTAssertEqual(activity["sport"] as? String, "RIDE")
        XCTAssertEqual(activity["elapsedMs"] as? Int, 600_000)
        XCTAssertEqual(activity["avgHr"] as? Int, 141)
        XCTAssertEqual(activity["description"] as? String, "Catatan")
        XCTAssertEqual(activity["hideStartM"] as? Int, 40)
        let points = try XCTUnwrap(json["points"] as? [[String: Any]])
        XCTAssertEqual(points.map { $0["leg"] as? Int }, [0, 0, 1])
        XCTAssertEqual(points.map { $0["activityId"] as? Int }, [1, 1, 1])
        XCTAssertEqual(points.last?["timeMs"] as? Int, 1_700_000_300_000)
        let route = try XCTUnwrap((json["routes"] as? [[String: Any]])?.first)
        XCTAssertEqual((route["eventCutoff"] as? [String: Any])?["stopMin"] as? Int, 30)
        XCTAssertEqual((json["routePoints"] as? [[String: Any]])?.count, 2)
        XCTAssertEqual(((json["sensors"] as? [[String: Any]])?.first)?["address"] as? String, "AA:BB")
        let parts = try XCTUnwrap(json["components"] as? [[String: Any]]), events = try XCTUnwrap(json["componentEvents"] as? [[String: Any]])
        XCTAssertEqual(parts.map { $0["type"] as? String }, ["CHAIN", "TIRES"])
        XCTAssertEqual(parts.last?["active"] as? Bool, false)
        XCTAssertEqual(events.map { $0["note"] as? String }, ["KMC X11", "Tambal"])
        XCTAssertEqual(events.last?["componentId"] as? Int, parts.last?["id"] as? Int)

        // Android's BackupPrivacy has no defaults for lat and lon.
        prefs.set(Data(), forKey: "privacy.zone")
        let cleared = try XCTUnwrap(JSONSerialization.jsonObject(with: journal.backup(defaults: prefs).data) as? [String: Any])
        let privacy = try XCTUnwrap(cleared["privacy"] as? [String: Any])
        XCTAssertTrue(privacy["lat"] is NSNull && privacy["lon"] is NSNull)
        XCTAssertEqual(Polyline.encode([.init(latitude: 38.5, longitude: -120.2), .init(latitude: 40.7, longitude: -120.95),
                                        .init(latitude: 43.252, longitude: -126.453)]), "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
    }

    func testDiscardRemovesSessionAndRouteCanChangeWhileRecording() throws {
        let journal = try store()
        let origin = Date(timeIntervalSince1970: 1_700_000_000), clock = ContinuousClock.now
        try journal.begin(at: origin, clock: clock)
        for i in 0..<4 {
            let fix = CLLocation(coordinate: .init(latitude: -6.175, longitude: 106.8249 + Double(i) * 0.0002), altitude: 0,
                                 horizontalAccuracy: 4, verticalAccuracy: 5, course: -1, speed: -1, timestamp: origin.addingTimeInterval(Double(i) * 4))
            try journal.append([fix], receivedAt: fix.timestamp, clock: clock.advanced(by: .seconds(i * 4)))
        }
        XCTAssertGreaterThan(try journal.context.fetchCount(FetchDescriptor<TrackPoint>()), 0)
        let line = (0..<5).map { GeoSample(latitude: -6.175, longitude: 106.8249 + Double($0) * 0.001) }
        let turn = line + [GeoSample(latitude: -6.170, longitude: 106.8289)]
        try journal.follow(RouteShape(name: "Baru", sport: .ride, samples: turn, stops: [], source: ""), budget: nil)
        XCTAssertTrue(journal.isRecording)
        XCTAssertEqual(journal.plan.route?.name, "Baru")
        let cues = try XCTUnwrap(journal.guidance).upcoming(at: 0)
        XCTAssertEqual(cues.first?.words, "Belok kiri")
        XCTAssertEqual(cues.first?.symbol, "arrow.turn.up.left")
        XCTAssertEqual(RecordingView.distance(1234), "1,2 km")
        XCTAssertEqual(RecordingView.distance(86), "90 m")
        try journal.follow(nil, budget: nil)
        XCTAssertNil(journal.guidance)

        try journal.discard()
        XCTAssertNil(journal.ride)
        XCTAssertFalse(journal.isRecording)
        XCTAssertEqual(try journal.context.fetchCount(FetchDescriptor<Ride>()), 0)
        XCTAssertEqual(try journal.context.fetchCount(FetchDescriptor<TrackPoint>()), 0)
    }

    func testRouteProfileReportsRemainingAndNextClimb() throws {
        // Flat for 500 m, 5% up for 400 m, then flat to 1,5 km.
        let samples = (0...150).map { i -> GeoSample in
            let meters = Double(i) * 10
            return GeoSample(latitude: -6.2, longitude: 106.8 + meters / 110_574, altitude: 20 + min(20, max(0, (meters - 500) * 0.05)))
        }
        let profile = try XCTUnwrap(RouteProfile(RouteStats(samples)))
        XCTAssertEqual(profile.remainingGain(from: 0), 20, accuracy: 4)
        XCTAssertEqual(profile.remainingGain(from: 1000), 0, accuracy: 0.5)
        let climb = try XCTUnwrap(profile.nextClimb(from: 100))
        XCTAssertEqual(climb.grade, 3, accuracy: 0.6)
        XCTAssertEqual(climb.away, 360, accuracy: 30)
        XCTAssertNil(profile.nextClimb(from: 1000))
        XCTAssertTrue(RecordingView.climb(profile, from: 100).hasPrefix("▲ "))
        XCTAssertEqual(RecordingView.climb(profile, from: 1000), "Tanjakan selesai")
        // A summit 400 m past a sparse sample still has climb left halfway up.
        let sparse = [0.0, 400, 800].enumerated().map { i, m in
            GeoSample(latitude: -6.2, longitude: 106.8 + m / 110_574, altitude: [20.0, 20, 60][i])
        }
        XCTAssertEqual(try XCTUnwrap(RouteProfile(RouteStats(sparse))).remainingGain(from: 600), 17, accuracy: 4)
        // A 300 m height jump across a gap between two flat segments is not a climb.
        let split = (0...40).map { i in
            GeoSample(latitude: -6.2, longitude: 106.8 + Double(i) * 10 / 110_574 + (i > 20 ? 0.01 : 0), altitude: i > 20 ? 320 : 20, segment: i > 20 ? 1 : 0)
        }
        let gap = try XCTUnwrap(RouteProfile(RouteStats(split)))
        XCTAssertEqual(gap.remainingGain(from: 0), 0, accuracy: 0.1)
        XCTAssertNil(gap.nextClimb(from: 0))
        var holed = samples
        holed[70].altitude = nil
        XCTAssertEqual(RecordingView.climb(try XCTUnwrap(RouteProfile(RouteStats(holed))), from: 100), "Elevasi rute tidak lengkap")
        XCTAssertNil(RouteProfile(RouteStats(samples.map { GeoSample(latitude: $0.latitude, longitude: $0.longitude) })))
    }

    func testAthleteLimitsMatchAndroid() {
        func limit(_ key: String) -> (key: String, label: String, range: ClosedRange<Double>, decimal: Bool) {
            AthleteParameters.limits.first { $0.key == key }!
        }
        XCTAssertEqual(AthleteParameters.parse("54,5", limit("weight")), 54.5)
        XCTAssertNil(AthleteParameters.parse("29", limit("weight")))
        XCTAssertNil(AthleteParameters.parse("91", limit("age")))
        XCTAssertNil(AthleteParameters.parse("30,5", limit("age")))
        XCTAssertNil(AthleteParameters.parse("99", limit("maxHR")))
        XCTAssertEqual(AthleteParameters.parse("800", limit("ftp")), 800)
    }
}
