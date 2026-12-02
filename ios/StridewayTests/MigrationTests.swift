import Foundation
import SwiftData
import XCTest
@testable import Strideway

// The two entity shapes shipped by the recorder-only build.
private enum RecorderSchema {
    @Model final class Ride {
        @Attribute(.unique) var id: UUID
        var started: Date
        var finished: Date?
        var meters = 0.0
        var moving = 0.0
        var elapsed = 0.0
        var pointCount = 0
        init(started: Date) { id = UUID(); self.started = started }
    }
    @Model final class TrackPoint {
        var rideID: UUID
        var sequence: Int
        var startsSegment: Bool
        var latitude: Double
        var longitude: Double
        var timestamp: Date
        init(id: UUID) {
            rideID = id
            sequence = 0
            startsSegment = true
            latitude = -6
            longitude = 106
            timestamp = .now
        }
    }
}

@MainActor final class MigrationTests: XCTestCase {
    func testRecorderDatabaseUpgradesWithFinishedAndInterruptedRides() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "default.store")
        let id: UUID = try autoreleasepool {
            let db = try ModelContainer(for: RecorderSchema.Ride.self, RecorderSchema.TrackPoint.self,
                                        configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
            let ride = RecorderSchema.Ride(started: .now)
            ride.finished = .now
            ride.meters = 150
            db.mainContext.insert(ride)
            let draft = RecorderSchema.Ride(started: .now)
            draft.pointCount = 1
            db.mainContext.insert(draft)
            db.mainContext.insert(RecorderSchema.TrackPoint(id: draft.id))
            try db.mainContext.save()
            return draft.id
        }
        let db = try ModelContainer(for: Ride.self, TrackPoint.self, SavedCourse.self, TrainingPlan.self,
                                    BikePart.self, BikeService.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        let journal = try RideJournal(container: db)
        XCTAssertEqual(journal.ride?.id, id)
        XCTAssertEqual(journal.ride?.sport, .ride)
        XCTAssertEqual(journal.path.first?.coordinates.count, 1)
        XCTAssertFalse(journal.isRecording)
        let rides = try db.mainContext.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.finished != nil }))
        XCTAssertEqual(rides.first?.meters, 150)
    }
}
