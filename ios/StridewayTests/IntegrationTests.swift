import CoreLocation
import SwiftData
import XCTest
@testable import Strideway

private final class StubTransport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let body: String
        var status = 200
        switch url.host {
        case "brouter.de":
            let args = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard args.contains(.init(name: "lonlats", value: "106.0,-6.0|106.001,-6.0")),
                  args.contains(.init(name: "profile", value: "hiking-beta")) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            if args.contains(.init(name: "alternativeidx", value: "2")) {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
            }
            body = #"{"features":[{"geometry":{"type":"LineString","coordinates":[[106,-6,20],[106.0002,-5.9998,26],[106.001,-6,25]]}}]}"#
        case "openrouter.ai":
            guard request.httpMethod == "POST", url.path == "/api/v1/chat/completions" else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
            }
            status = request.value(forHTTPHeaderField: "Authorization") == "Bearer test-only" ? 200 : 401
            body = #"{"choices":[{"message":{"content":"Jawaban uji"}}]}"#
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)); return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class IntegrationTests: XCTestCase {
    private let a = GeoSample(latitude: -6, longitude: 106, altitude: 20)
    private let b = GeoSample(latitude: -6, longitude: 106.001, altitude: 26)
    private func transport() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubTransport.self]
        return URLSession(configuration: config)
    }

    func testRealRoadGeometryAndFailureDoNotReturnStraightFallback() async throws {
        let router = RoadRouter(session: transport())
        let route = try await router.calculate(stops: [a, b], sport: .run, alternative: 0)
        XCTAssertEqual(route.samples.count, 3)
        XCTAssertEqual(route.samples[1].latitude, -5.9998)
        XCTAssertEqual(route.stops, [a, b])
        do {
            _ = try await router.calculate(stops: [a, b], sport: .run, alternative: 2)
            XCTFail("Offline route should throw")
        } catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
    }

    func testRemoteCoachSuccessAndRejectedCredentialWithMockTransport() async throws {
        let service = CoachService(session: transport())
        let approved = CoachRequest(model: "test/model", content: "Data agregat 1 km; beri saran.")
        let answer = try await service.send(approved, key: "test-only")
        XCTAssertEqual(answer, "Jawaban uji")
        do {
            _ = try await service.send(approved, key: "invalid-test")
            XCTFail("Expected provider denial")
        } catch { XCTAssertTrue(error.localizedDescription.contains("ditolak")) }
    }

    func testImportExportPreservesGapsAndRejectsOversizeOrInvalidCoordinates() throws {
        let points = [a, b, GeoSample(latitude: 2, longitude: 100, segment: 1),
                      GeoSample(latitude: 2, longitude: 100.001, segment: 1)]
        let gpx = TrackDocuments.gpx(name: "Senin & Selasa", samples: points, sport: .run)
        let route = try TrackDocuments.decode(gpx, extension: "GPX", fallback: "uji", sport: .ride)
        XCTAssertEqual(route.sport, .run)
        XCTAssertEqual(route.name, "Senin & Selasa")
        XCTAssertEqual(route.sections.map(\.coordinates.count), [2, 2])
        let stats = RouteStats(route.samples)
        XCTAssertEqual(stats.meters, 222, accuracy: 2)
        XCTAssertNil(stats.ascent)
        XCTAssertEqual(stats.elevation.count, 2)
        let summary = FileAnalysis(route).summary
        XCTAssertTrue(summary.contains("Belum diketahui"))
        XCTAssertFalse(summary.contains("106.001"))
        XCTAssertThrowsError(try TrackDocuments.decode(Data(count: TrackDocuments.maxBytes + 1),
                                                       extension: "fit", fallback: "x", sport: .run))
        let invalid = "<gpx><trk><trkseg><trkpt lat=\"91\" lon=\"106\"/></trkseg></trk></gpx>"
        XCTAssertThrowsError(try TrackDocuments.decode(Data(invalid.utf8), extension: "gpx", fallback: "x", sport: .ride))
    }

    func testScheduleGenerationProgressionAndActiveTimeIntervalTransition() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let end = calendar.date(byAdding: .day, value: 35, to: start)!
        let days: Set<Int> = [3, 5, 7]
        let sessions = try TrainingPlan.generate(from: start, until: end, weekdays: days, level: 1, sport: .run,
                                                 focus: 1, calendar: calendar)
        XCTAssertTrue(sessions.allSatisfy { days.contains(calendar.component(.weekday, from: $0.date)) && $0.workout.sport == .run })
        XCTAssertGreaterThan(sessions.count, 12)
        XCTAssertEqual(sessions.last?.workout.title, "Pemulihan aktif")
        let workout = sessions[0].workout
        let warmup = try XCTUnwrap(workout.current(at: 0))
        XCTAssertEqual(workout.current(at: warmup.remaining)?.index, 2)
        XCTAssertNil(workout.current(at: Double(workout.minutes * 60)))
        XCTAssertThrowsError(try TrainingPlan.generate(from: start, until: end, weekdays: [], level: 1, sport: .ride, focus: 0))
    }

    func testGuidedRunRestoresRouteIntervalBudgetAndCheckpointFromDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let config = ModelConfiguration(url: dir.appending(path: "test.sqlite"), cloudKitDatabase: .none)
        func open() throws -> RideJournal {
            try RideJournal(container: ModelContainer(for: Ride.self, TrackPoint.self, SavedCourse.self, configurations: config))
        }
        let route = RouteShape(name: "Lintasan A", sport: .run, samples: [a, b], stops: [a, b], source: "uji")
        let budget = EventBudget(limitMinutes: 120, stopMinutes: 15, speedKMH: 10)
        let workout = Workout.build(kind: 1, sport: .run, level: 1)
        XCTAssertEqual(budget.estimate(meters: 10000), 4500)
        let id: UUID = try autoreleasepool {
            let journal = try open()
            try journal.configure(.init(sport: .run, route: route, budget: budget, workout: workout))
            let start = Date.now, clock = ContinuousClock.now
            try journal.begin(at: start, clock: clock)
            let fix = CLLocation(coordinate: a.coordinate, altitude: 20, horizontalAccuracy: 3, verticalAccuracy: 3,
                                 timestamp: start.addingTimeInterval(1))
            try journal.append([fix], receivedAt: fix.timestamp, clock: clock.advanced(by: .seconds(1)))
            XCTAssertEqual(journal.ride?.awayFromRoute ?? 1, 0, accuracy: 0.01)
            XCTAssertThrowsError(try journal.configure(.init()))
            return try XCTUnwrap(journal.ride?.id)
        }
        let journal = try open()
        XCTAssertEqual(journal.ride?.id, id)
        XCTAssertEqual(journal.ride?.sport, .run)
        XCTAssertEqual(journal.plan.route?.samples, route.samples)
        XCTAssertEqual(journal.plan.workout?.id, workout.id)
        XCTAssertEqual(journal.plan.budget, budget)
        XCTAssertFalse(journal.isRecording)
        XCTAssertEqual(journal.elapsed(), 1)
        try journal.finish()
        XCTAssertNil(journal.plan.route)
        XCTAssertNil(journal.plan.workout)
        let archived = try XCTUnwrap(journal.context.fetch(FetchDescriptor<Ride>()).first)
        XCTAssertEqual(archived.workoutID, workout.id)
        XCTAssertEqual(try journal.samples(for: archived).first?.altitude, 20)
    }

    func testRouteMatcherReturnsAlongRetracedRoad() throws {
        let matcher = RouteMatcher([a, b, a])
        let middle = CLLocationCoordinate2D(latitude: a.latitude, longitude: (a.longitude + b.longitude) / 2)
        let turn = try XCTUnwrap(matcher.match(b.coordinate, near: 0, traveled: matcher.total / 2))
        let returning = try XCTUnwrap(matcher.match(middle, near: turn.along, traveled: matcher.total / 4))
        let finish = try XCTUnwrap(matcher.match(a.coordinate, near: returning.along, traveled: matcher.total / 4))
        XCTAssertEqual(returning.along, matcher.total * 0.75, accuracy: 1)
        XCTAssertEqual(finish.along, matcher.total, accuracy: 1)
    }

    func testRouteMatcherDoesNotProjectAcrossImportedGaps() throws {
        var c = GeoSample(latitude: -5, longitude: 106, segment: 1)
        var d = c
        d.longitude += 0.001
        c.altitude = nil
        let matcher = RouteMatcher([a, b, c, d])
        XCTAssertEqual(matcher.total, 222, accuracy: 2)
        let between = try XCTUnwrap(matcher.match(.init(latitude: -5.5, longitude: 106), near: nil))
        XCTAssertGreaterThan(between.away, 40_000)
    }
}
