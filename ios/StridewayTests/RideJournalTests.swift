import CoreLocation
import SwiftData
import XCTest
@testable import Strideway

@MainActor
final class RideJournalTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)
    private let clock = ContinuousClock.now

    private func fix(_ seconds: Double, _ longitude: Double, accuracy: Double = 4,
                     speed: Double = -1) -> CLLocation {
        CLLocation(coordinate: .init(latitude: -6.175, longitude: longitude), altitude: 0,
                   horizontalAccuracy: accuracy, verticalAccuracy: 5, course: -1, speed: speed,
                   timestamp: origin.addingTimeInterval(seconds))
    }

    private func store(_ url: URL? = nil) throws -> RideJournal {
        let config = url.map { ModelConfiguration(url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Ride.self, TrackPoint.self, configurations: config)
        return try RideJournal(container: container)
    }

    private func append(_ seconds: Double, _ longitude: Double, to journal: RideJournal) throws {
        try journal.append([fix(seconds, longitude)], receivedAt: origin.addingTimeInterval(seconds),
                           clock: clock.advanced(by: .seconds(seconds)))
    }

    func testSustainedOffRouteReplacesOnlySessionNavigation() throws {
        let journal = try store()
        let course = RouteShape(name: "Event", sport: .ride, samples: [
            GeoSample(latitude:-6.175,longitude:106.80), GeoSample(latitude:-6.175,longitude:106.81)
        ],stops:[],source:"GPX")
        let budget = EventBudget(limitMinutes:60, stopMinutes:5, speedKMH:18)
        let workout = Workout.build(kind:2,sport:.ride,level:1,progression:0)
        try journal.configure(.init(sport:.ride,route:course,budget:budget,workout:workout))
        try journal.begin(at:origin,clock:clock)
        try append(1,106.82,to:journal)
        try append(6,106.82,to:journal)
        XCTAssertEqual(journal.guidance?.offRoute,true)
        XCTAssertEqual(journal.guidance?.needsNewRoute(at:origin.addingTimeInterval(15)),false)
        try append(16,106.82,to:journal)
        XCTAssertEqual(journal.guidance?.needsNewRoute(at:origin.addingTimeInterval(16)),true)
        let id = journal.ride?.id
        var new = course
        new.name = "BRouter"; new.samples[0].longitude = 106.82
        try journal.reroute(new)
        XCTAssertEqual(journal.ride?.meters,0)
        XCTAssertEqual(journal.ride?.pointCount,1)
        let recovered = try RideJournal(container:journal.container)
        XCTAssertEqual(recovered.ride?.id,id)
        XCTAssertEqual(recovered.plan.route?.name,"Event")
        XCTAssertEqual(recovered.plan.route?.samples,new.samples)
        XCTAssertEqual(recovered.plan.budget,budget)
        XCTAssertEqual(recovered.plan.workout?.id,workout.id)
    }

    func testAverageSpeedUsesMovingTimeLikeAndroid() {
        let ride = Ride(started: origin)
        ride.elapsed = 3600
        ride.meters = 10000
        XCTAssertEqual(ride.averageSpeedKMH, 0)
        ride.moving = 1800
        XCTAssertEqual(ride.averageSpeedKMH, 20)
    }

    func testBatchPeakIsIndependentOfDisplayExpiryAndGeometryThreshold() throws {
        let journal = try store()
        try journal.begin(at: origin, clock: clock)
        let fixes = [fix(1, 106, speed: 3), fix(2, 106.00001, speed: 8), fix(5, 106.0001, speed: 4)]
        try journal.append(fixes, receivedAt: origin.addingTimeInterval(22), clock: clock.advanced(by: .seconds(22)))
        XCTAssertEqual(journal.ride?.pointCount, 2)
        XCTAssertEqual(journal.ride?.maxSpeed, 8)
        XCTAssertEqual(journal.speed(at: origin.addingTimeInterval(22)), 0)
    }

    func testPauseResumeSeparatesSegmentsAndTimes() throws {
        let journal = try store()
        try journal.begin(at: origin, clock: clock)
        try append(1, 106.8200, to: journal)
        try append(5, 106.8202, to: journal)
        let meters = try XCTUnwrap(journal.ride?.meters)
        XCTAssertEqual(meters, 22, accuracy: 1)
        XCTAssertGreaterThan(journal.speed(at: origin.addingTimeInterval(5)), 5)
        XCTAssertEqual(journal.speed(at: origin.addingTimeInterval(16)), 0)
        journal.stopClock(at: clock.advanced(by: .seconds(8)))
        try append(60, 107, to: journal)
        XCTAssertEqual(journal.speed(), 0)
        XCTAssertEqual(journal.elapsed(), 8)
        try journal.begin(at: origin.addingTimeInterval(100), clock: clock.advanced(by: .seconds(100)))
        try append(101, 108, to: journal)
        XCTAssertEqual(journal.ride?.meters, meters)
        XCTAssertEqual(journal.ride?.moving ?? 0, 4, accuracy: 0.01)
        XCTAssertEqual(journal.elapsed(at: clock.advanced(by: .seconds(101))), 9)
        XCTAssertEqual(journal.path.map(\.coordinates.count), [2, 1])
    }

    func testDiskRecoveryContinuesSameIDOrFinishesFromCheckpoint() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "rides.store")
        let id: UUID = try autoreleasepool {
            let journal = try store(url)
            try journal.begin(at: origin, clock: clock)
            try append(1, 106.8200, to: journal)
            try append(5, 106.8202, to: journal)
            return try XCTUnwrap(journal.ride?.id)
        }
        try autoreleasepool {
            let journal = try store(url)
            XCTAssertFalse(journal.isRecording)
            XCTAssertEqual(journal.elapsed(), 5)
            XCTAssertEqual(journal.ride?.id, id)
            try journal.begin(at: origin.addingTimeInterval(1000), clock: clock.advanced(by: .seconds(1000)))
            try append(1001, 108, to: journal)
        }
        try autoreleasepool {
            let journal = try store(url)
            XCTAssertEqual(journal.ride?.id, id)
            XCTAssertEqual(journal.elapsed(), 6)
            XCTAssertEqual(journal.path.map(\.coordinates.count), [2, 1])
            try journal.finish()
            XCTAssertNil(journal.ride)
        }
        let journal = try store(url)
        XCTAssertNil(journal.ride)
        let rides = try journal.context.fetch(FetchDescriptor<Ride>())
        XCTAssertEqual(rides.map(\.id), [id])
        let ride = try XCTUnwrap(rides.first)
        XCTAssertNotNil(ride.finished)
        XCTAssertEqual(ride.moving, 4, accuracy: 0.01)
        XCTAssertEqual(ride.meters, 22, accuracy: 1)
        XCTAssertEqual(try journal.path(for: ride).map(\.coordinates.count), [2, 1])
    }

    func testInvalidStaleAndOutOfOrderFixesDoNotChangeTotals() throws {
        let journal = try store()
        try journal.begin(at: origin, clock: clock)
        try append(1, 106.82, to: journal)
        let bad = [fix(-1, 106), fix(0, 106), fix(2, 106, accuracy: -1), fix(3, 106, accuracy: 100),
                   fix(50, 106)]
        try journal.append(bad, receivedAt: origin.addingTimeInterval(4), clock: clock.advanced(by: .seconds(4)))
        try journal.append([fix(5, 106)], receivedAt: origin.addingTimeInterval(60),
                           clock: clock.advanced(by: .seconds(60)))
        XCTAssertEqual(journal.ride?.pointCount, 1)
        XCTAssertEqual(journal.ride?.meters, 0)
        XCTAssertEqual(journal.ride?.moving, 0)
    }

    func testGPSLossStartsNewSegmentAndOutlierNeverBecomesAnchor() throws {
        let journal = try store()
        try journal.begin(at: origin, clock: clock)
        try append(1, 106.82, to: journal)
        try append(2, 106.820001, to: journal)
        try append(32, 107, to: journal)
        try append(33, 108, to: journal)
        try append(34, 108.0001, to: journal)
        XCTAssertEqual(journal.path.map(\.coordinates.count), [1, 1, 1])
        XCTAssertEqual(journal.ride?.meters, 0)
        XCTAssertEqual(journal.ride?.moving, 0)
    }

    func testRecentStationaryFixTimesMovementAndRejectsInstantJump() throws {
        let journal = try store()
        try journal.begin(at: origin, clock: clock)
        for second in 1...60 {
            try append(Double(second), 106.82, to: journal)
        }
        try append(61, 106.8201, to: journal)
        XCTAssertEqual(journal.ride?.moving ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(journal.ride?.meters ?? 0, 11, accuracy: 1)
        // A persistent ~110 m shift eventually appears slower than 45 m/s if timed
        // against the pre-jump location. It must stay disconnected.
        for second in 62...70 {
            try append(Double(second), 106.8211, to: journal)
        }
        XCTAssertEqual(journal.path.map(\.coordinates.count), [2, 1])
        XCTAssertEqual(journal.ride?.meters ?? 0, 11, accuracy: 1)
        XCTAssertEqual(journal.ride?.moving ?? 0, 1, accuracy: 0.001)
    }
}
