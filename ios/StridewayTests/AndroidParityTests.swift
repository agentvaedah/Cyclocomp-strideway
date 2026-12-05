import SwiftData
import XCTest
@testable import Strideway

@MainActor final class AndroidParityTests: XCTestCase {
    func testRoundTripElapsedAndSensorsExcludeSegmentBreaks() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let journal = try RideJournal(container: ModelContainer(for: Ride.self, TrackPoint.self, configurations: config))
        let offsets = [0,10,3600,3610]
        let samples = offsets.enumerated().map { i,t in
            GeoSample(latitude: 0, longitude: Double(i)*0.0001, altitude: Double(i)*4,
                      time: Date(timeIntervalSince1970: 1_720_000_000 + Double(t)), hr: 145+i, cadence: 90, power: 205, segment: i/2)
        }
        let ride = try journal.importActivity(.init(name:"Senin & Selasa", sport:.ride, samples:samples, stops:[], source:"TCX"))
        XCTAssertEqual(ride.elapsed,20)
        XCTAssertEqual(ride.moving,20)
        XCTAssertEqual(ride.averageHR,146.5)
        ride.elapsed += 8 // Waiting for the first GPS sample was active time.
        let doc = try TrackDocuments.tcx(ride: ride, samples: journal.samples(for: ride))
        let shape = try TrackDocuments.decode(doc, extension:"tcx", fallback:"uji", sport:.run)
        XCTAssertEqual(shape.sections.map(\.coordinates.count),[2,2])
        XCTAssertEqual(shape.samples.compactMap(\.power),[205,205,205,205])
        XCTAssertEqual(shape.activities?.first?.name,"Senin & Selasa")
        XCTAssertEqual(try journal.importActivity(shape, activeSeconds: shape.activities?.first?.activeSeconds).elapsed,28)
    }

    func testZoneSplitsACrossingWithBothSamplesOutside() {
        let zone = PrivacyZone(latitude: 0, longitude: 179.999, radius: 200)
        let path = [179.990, -179.990, -179.980].map { GeoSample(latitude: 0, longitude: $0) }
        XCTAssertEqual(zone.trim(path).map(\.segment), [1, 2, 2])
    }

    func testMixedTCXRetainsWorkoutBoundaries() throws {
        func part(_ sport: String) -> String {
            "<Activity Sport=\"\(sport)\"><Lap><Track><Trackpoint><Position><LatitudeDegrees>1</LatitudeDegrees><LongitudeDegrees>2</LongitudeDegrees></Position></Trackpoint></Track></Lap></Activity>"
        }
        let data = Data(("<TrainingCenterDatabase><Activities>" + part("Running") + part("Biking") + "</Activities></TrainingCenterDatabase>").utf8)
        let result = try SportTrackFile.decode(data, fileExtension:"tcx")
        XCTAssertEqual(result.activities.map(\.start),[0,1])
        XCTAssertEqual(result.activities.map(\.end),[1,2])
        XCTAssertEqual(result.activities.compactMap(\.sport),["run","ride"])
    }

    func testPowerZonesShortIntervalsAndLegacyPlanDecoding() throws {
        let sessions = CyclingWorkouts.library(level: 2)
        XCTAssertEqual(sessions.count,16)
        let ramp = try XCTUnwrap(sessions.first { $0.title == "Ramp test" })
        XCTAssertEqual(ramp.current(at: 300)?.step.target(ftp: 200),"90–90 W")
        let short = try XCTUnwrap(sessions.first { $0.title == "Anaerobik 8x30/30" })
        XCTAssertEqual(short.current(at: 900)?.remaining,30)
        let legacy = Data(#"{"id":"70A7F883-44FE-44CF-ACE3-A2B661973786","label":"Tempo","minutes":2,"effort":7}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(WorkoutStep.self,from:legacy).seconds,120)
    }

    func testTurnHoldAndBLEMeasurements() throws {
        let shape = RouteShape(name:"Siku",sport:.ride,samples:[
            .init(latitude:0,longitude:0),.init(latitude:0.001,longitude:0),.init(latitude:0.001,longitude:0.001)
        ],stops:[],source:"GPX")
        var guidance = TurnGuidance(shape)
        XCTAssertEqual(guidance.cues.first?.words,"Belok kanan")
        let start = Date.now
        _ = guidance.update(along:0,away:60,at:start)
        XCTAssertFalse(guidance.offRoute)
        XCTAssertEqual(guidance.update(along:0,away:60,at:start.addingTimeInterval(9)),"Keluar rute.")
        XCTAssertFalse(guidance.needsNewRoute(at: start.addingTimeInterval(15)))
        XCTAssertTrue(guidance.needsNewRoute(at: start.addingTimeInterval(19)))
        XCTAssertEqual(guidance.update(along:0,away:4,at:start.addingTimeInterval(21)),"Kembali di rute.")
        guard case .heart(164) = SportMeasurement.parse("2A37",Data([1,164,0])),
              case .power(260) = SportMeasurement.parse("2A63",Data([0,0,4,1])),
              case .crank(3,1024) = SportMeasurement.parse("2A5B",Data([2,3,0,0,4])) else {
            return XCTFail("Expected standard Bluetooth measurements")
        }
        XCTAssertNil(SportMeasurement.parse("2A5B",Data([3,0])))
    }
}
