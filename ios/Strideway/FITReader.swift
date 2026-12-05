import Foundation

enum FITReader {
    private typealias Issue = SportTrackFile.ImportIssue

    private struct Field {
        let id: Int, size: Int, type: Int
    }
    private struct Definition {
        let message: Int, bigEndian: Bool, fields: [Field], developerBytes: Int
    }

    private struct Cursor {
        let bytes: [UInt8]
        var offset: Int, end: Int
        mutating func skip(_ count: Int) throws {
            guard count <= end - offset else { throw Issue.invalid }
            offset += count
        }
        mutating func number(_ count: Int = 1, bigEndian: Bool = false) throws -> Int {
            let start = offset
            try skip(count)
            var value = 0
            for index in 0..<count {
                let byte = bytes[start + (bigEndian ? index : count - index - 1)]
                value = value << 8 | Int(byte)
            }
            return value
        }

        mutating func definition(hasDeveloperFields: Bool) throws -> Definition {
            try skip(1)
            let architecture = try number()
            guard architecture <= 1 else { throw Issue.invalid }
            let big = architecture == 1
            let message = try number(2, bigEndian: big)
            let count = try number()
            var fields: [Field] = []
            for _ in 0..<count {
                fields.append(try Field(id: number(), size: number(), type: number() & 0x1f))
            }
            var developerBytes = 0
            if hasDeveloperFields {
                let count = try number()
                for _ in 0..<count {
                    try skip(1)
                    developerBytes += try number()
                    try skip(1)
                }
            }
            return Definition(message: message, bigEndian: big, fields: fields, developerBytes: developerBytes)
        }

        mutating func scalar(_ field: Field, bigEndian: Bool) throws -> Int? {
            let size: Int
            switch field.type {
            case 0, 1, 2, 10: size = 1
            case 3, 4, 11: size = 2
            case 5, 6, 12: size = 4
            default: try skip(field.size); return nil
            }
            guard size == field.size else { try skip(field.size); return nil }
            let raw = try number(size, bigEndian: bigEndian)
            let limit = 1 << (8 * size)
            switch field.type {
            case 1, 3, 5:
                guard raw != limit / 2 - 1 else { return nil }
                return raw < limit / 2 ? raw : raw - limit
            case 10...12: return raw != 0 ? raw : nil
            default: return raw != limit - 1 ? raw : nil
            }
        }
    }

    static func decode(_ data: Data) throws -> SportTrackFile {
        let bytes = Array(data)
        guard bytes.count >= 14, bytes[8..<12].elementsEqual(".FIT".utf8) else { throw Issue.invalid }
        let headerSize = Int(bytes[0])
        guard headerSize >= 12, headerSize <= bytes.count - 2 else { throw Issue.invalid }
        var cursor = Cursor(bytes: bytes, offset: 4, end: bytes.count)
        let payload = try cursor.number(4)
        let end = headerSize + payload
        guard end + 2 == bytes.count, checksum(bytes) == 0 else { throw Issue.invalid }
        cursor.offset = headerSize
        cursor.end = end
        var track = SportTrackFile()
        var definitions = [Int: Definition]()
        var lastTime: Int?
        var segment = 0
        while cursor.offset < cursor.end {
            let header = try cursor.number()
            let compressed = header & 0x80 != 0
            let local = compressed ? (header >> 5) & 3 : header & 15
            if !compressed, header & 0x40 != 0 {
                definitions[local] = try cursor.definition(hasDeveloperFields: header & 0x20 != 0)
                continue
            }
            guard let definition = definitions[local] else { throw Issue.invalid }
            var fields: [Int: Int] = [:]
            for field in definition.fields where !compressed || field.id != 253 {
                fields[field.id] = try cursor.scalar(field, bigEndian: definition.bigEndian)
            }
            try cursor.skip(definition.developerBytes)
            var time = fields[253]
            if compressed {
                if let lastTime { time = lastTime + ((header - lastTime) & 31) }
                else { time = nil }
            }
            if let time { lastTime = time }
            switch definition.message {
            case 12, 18:
                guard track.sport == nil else { continue }
                switch fields[definition.message == 12 ? 0 : 5] {
                case 1: track.sport = "run"
                case 2: track.sport = "ride"
                default: break
                }
            case 21 where fields[0] == 0:
                // A timer stop (including stop-all/disable) ends the track leg.
                if let kind = fields[1], [1, 4, 8, 9].contains(kind) { segment += 1 }
            case 20:
                guard let y = fields[0], let x = fields[1] else { continue }
                let lat = Double(y) * 180 / 2_147_483_648, lon = Double(x) * 180 / 2_147_483_648
                guard (-90...90).contains(lat), (-180...180).contains(lon) else { continue }
                guard track.points.count < SportTrackFile.maxPoints else { throw Issue.tooLarge }
                let altitude = (fields[78] ?? fields[2]).map { Double($0) / 5 - 500 }
                track.points.append(.init(latitude: lat, longitude: lon, altitude: altitude,
                                          timestamp: time.map { Date(timeIntervalSince1970: Double($0) + 631_065_600) },
                                          heartRate: fields[3], cadence: fields[4], power: fields[7], segment: segment))
            default: break
            }
        }
        return track
    }

    private static let table: [UInt16] = (0..<256).map { byte in
        var value = UInt16(byte)
        for _ in 0..<8 { value = value & 1 != 0 ? (value >> 1) ^ 0xa001 : value >> 1 }
        return value
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt16 {
        bytes.reduce(UInt16(0)) { ($0 >> 8) ^ table[Int(($0 ^ UInt16($1)) & 255)] }
    }
}
