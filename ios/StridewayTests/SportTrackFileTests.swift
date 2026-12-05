import XCTest
@testable import Strideway

final class SportTrackFileTests: XCTestCase {
    private func tcx(_ xml: String) throws -> SportTrackFile {
        try SportTrackFile.decode(Data(xml.utf8), fileExtension: "TCX")
    }

    func testTcxImportsMetricsAndKeepsTrackBoundaries() throws {
        let xml = """
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"
                                xmlns:e="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
          <Activities><Activity Sport="Running"><Lap>
            <Track><Trackpoint><Time>2026-01-01T00:00:00.123Z</Time>
              <Position><LatitudeDegrees>-6.25</LatitudeDegrees><LongitudeDegrees>106.75</LongitudeDegrees></Position>
              <AltitudeMeters>-3.5</AltitudeMeters><HeartRateBpm><Value>135</Value></HeartRateBpm>
              <Extensions><e:TPX><e:RunCadence>85</e:RunCadence><e:Watts>215</e:Watts></e:TPX></Extensions>
            </Trackpoint><Trackpoint><Time>2026-01-01T00:01:00Z</Time></Trackpoint></Track>
            <Track><Trackpoint><Position><LatitudeDegrees>-6</LatitudeDegrees><LongitudeDegrees>107</LongitudeDegrees>
            </Position></Trackpoint></Track>
          </Lap></Activity></Activities></TrainingCenterDatabase>
        """
        let track = try tcx(xml)
        XCTAssertEqual(track.sport, "run")
        XCTAssertEqual(track.points.map(\.segment), [0, 1])
        let point = try XCTUnwrap(track.points.first)
        XCTAssertEqual(point.latitude, -6.25)
        XCTAssertEqual(point.longitude, 106.75)
        XCTAssertEqual(point.altitude, -3.5)
        XCTAssertEqual(point.heartRate, 135)
        XCTAssertEqual(point.cadence, 85)
        XCTAssertEqual(point.power, 215)
        XCTAssertEqual(try XCTUnwrap(point.timestamp).timeIntervalSince1970, 1_767_225_600.123, accuracy: 0.001)
        XCTAssertNil(track.points.last?.altitude)
    }

    func testTcxRejectsInvalidOrEmptyInput() {
        for xml in ["<gpx/>", "<TrainingCenterDatabase><Track>", "<TrainingCenterDatabase/>",
                    "<TrainingCenterDatabase><Track><Trackpoint><Position><LatitudeDegrees>180</LatitudeDegrees><LongitudeDegrees>6</LongitudeDegrees></Position></Trackpoint></Track></TrainingCenterDatabase>"] {
            XCTAssertThrowsError(try tcx(xml))
        }
    }

    // A standard 12-byte header, definition and data messages, and trailing FIT CRC.
    private func fit(_ body: [UInt8]) -> Data {
        let size = UInt32(body.count).littleEndian
        var data = Data([12, 0x20, 0, 0]) + withUnsafeBytes(of: size) { Data($0) } + Data(".FIT".utf8) + Data(body)
        var crc: UInt16 = 0
        for byte in data {
            crc ^= UInt16(byte)
            for _ in 0..<8 { crc = (crc & 1 == 0) ? crc >> 1 : (crc >> 1) ^ 0xa001 }
        }
        data.append(UInt8(truncatingIfNeeded: crc))
        data.append(UInt8(crc >> 8))
        return data
    }

    private let fitBody: [UInt8] = [
        // sport: cycling
        0x40, 0, 0, 12, 0, 1, 0, 1, 0, 0, 2,
        // record: big endian, timestamp, GPS, altitude, HR, cadence, power + two skipped developer bytes
        0x61, 0, 1, 0, 20, 7, 253, 4, 0x86, 0, 4, 0x85, 1, 4, 0x85, 2, 2, 0x84, 3, 1, 2, 4, 1, 2, 7, 2, 0x84, 1, 0, 2, 0,
        1, 0, 0, 0, 31, 0xe0, 0, 0, 0, 0x40, 0, 0, 0, 0x09, 0xe2, 130, 90, 0, 200, 0x12, 0x34,
        // a timer stop precedes a redefined record without timestamp or altitude
        0x42, 0, 0, 21, 0, 2, 0, 1, 0, 1, 1, 0, 2, 0, 1,
        0x41, 0, 0, 20, 0, 3, 0, 4, 0x85, 1, 4, 0x85, 3, 1, 2,
        0xa2, 0, 0, 0, 0xe0, 0, 0, 0, 0x40, 0xff
    ]

    func testFITEndianDeveloperFieldsTimerAndCompressedTime() throws {
        let track = try SportTrackFile.decode(fit(fitBody), fileExtension: "fit")
        XCTAssertEqual(track.sport, "ride")
        XCTAssertEqual(track.points.map(\.segment), [0, 1])
        let p = try XCTUnwrap(track.points.first)
        XCTAssertEqual(p.latitude, -45)
        XCTAssertEqual(p.longitude, 90)
        XCTAssertEqual(p.altitude, 6)
        XCTAssertEqual(p.heartRate, 130)
        XCTAssertEqual(p.cadence, 90)
        XCTAssertEqual(p.power, 200)
        let q = try XCTUnwrap(track.points.last)
        XCTAssertEqual(q.latitude, p.latitude)
        XCTAssertNil(q.heartRate)
        XCTAssertNil(q.altitude)
        XCTAssertEqual(q.timestamp?.timeIntervalSince1970, 631_065_634)
    }

    func testCompressedHeaderReplacesDefinedTimestamp() throws {
        let definition: [UInt8] = [0x40, 0, 0, 20, 0, 3, 253, 4, 0x86, 0, 4, 0x85, 1, 4, 0x85]
        let first: [UInt8] = [0, 31, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        let next: [UInt8] = [0x82, 0, 0, 0, 0, 0, 0, 0, 0x40]
        let file = try SportTrackFile.decode(fit(definition + first + next), fileExtension: "fit")
        XCTAssertEqual(file.points.count, 2)
        XCTAssertEqual(file.points.last?.longitude, 90)
        XCTAssertEqual(file.points.last?.timestamp?.timeIntervalSince1970, 631_065_634)
    }

    func testFITRejectsCorruptionTruncationAndUnknownDefinition() {
        var changed = fit(fitBody)
        changed[changed.endIndex - 4] ^= 0x08
        for data in [changed, Data(fit(fitBody).dropLast(2)), fit([0]), fit([0x40, 0, 0, 20, 0, 1, 253]),
                     fit([]), fit([0x40, 0, 0, 20, 0, 1, 0, 4, 0x85, 0, 1])] {
            XCTAssertThrowsError(try SportTrackFile.decode(data, fileExtension: "fit"))
        }
    }
}
