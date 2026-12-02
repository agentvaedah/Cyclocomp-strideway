import Foundation

struct SportTrackPoint {
    let latitude: Double
    let longitude: Double
    var altitude: Double?
    var timestamp: Date?
    var heartRate: Int?
    var cadence: Int?
    var power: Int?
    let segment: Int
}

struct FileActivity: Codable, Identifiable {
    let start: Int
    var end: Int
    let sport: String?
    var name: String?
    var activeSeconds: Double?
    var id: Int { start }
}

struct SportTrackFile {
    var activities = [FileActivity]()
    var name: String?
    var sport: String?
    var points: [SportTrackPoint] = []

    static let maxBytes = 32 * 1024 * 1024
    static let maxPoints = 200_000

    static func decode(_ data: Data, fileExtension: String) throws -> Self {
        guard data.count <= maxBytes else { throw ImportIssue.tooLarge }
        let track: Self
        switch fileExtension.lowercased() {
        case "tcx": track = try TCXReader().decode(data)
        case "fit": track = try FITReader.decode(data)
        default: throw ImportIssue.unsupported
        }
        guard !track.points.isEmpty else { throw ImportIssue.noCoordinates }
        return track
    }

    enum ImportIssue: LocalizedError {
        case tooLarge, noCoordinates, invalid, unsupported
        var errorDescription: String? {
            switch self {
            case .tooLarge: return "Berkas terlalu besar atau lintasannya terlalu panjang."
            case .noCoordinates: return "Berkas ini tidak memuat titik GPS yang dapat dipakai."
            case .invalid: return "Berkas latihan rusak atau tidak lengkap."
            case .unsupported: return "Format berkas latihan tidak didukung."
            }
        }
    }
}
