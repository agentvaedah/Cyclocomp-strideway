import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

final class TCXReader: NSObject, XMLParserDelegate {
    private var track = SportTrackFile()
    private var path: [String] = []
    private var segment = 0
    private var text = ""
    private var issue: SportTrackFile.ImportIssue?
    private var lapCount = 0
    private var timedLaps = 0
    private var currentActivity: FileActivity?
    private var point: Sample?
    private let seconds = ISO8601DateFormatter()
    private let fractions: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private struct Sample {
        var lat: Double?, lon: Double?, alt: Double?, date: Date?
        var hr: Int?, cadence: Int?, power: Int?
    }

    func decode(_ data: Data) throws -> SportTrackFile {
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        let parsed = parser.parse()
        if let issue { throw issue }
        guard parsed, parser.parserError == nil else { throw SportTrackFile.ImportIssue.invalid }
        return track
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        guard path.count < 64, !path.isEmpty || name == "TrainingCenterDatabase" else {
            issue = .invalid; parser.abortParsing(); return
        }
        let parent = path.last
        path.append(name)
        text = ""
        switch (parent, name) {
        case ("Activities", "Activity"):
            let sport: String?
            switch attributes["Sport"]?.lowercased() {
            case "biking", "cycling": sport = "ride"
            case "running": sport = "run"
            default: sport = nil
            }
            if track.sport == nil { track.sport = sport }
            lapCount = 0; timedLaps = 0
            currentActivity = FileActivity(start: track.points.count, end: track.points.count, sport: sport)
        case ("Activity", "Lap"): lapCount += 1
        case ("Track", "Trackpoint"): point = Sample()
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        // Cap text accumulation independently of binary attachments or lengthy notes.
        if text.utf8.count < 4096 { text += string.prefix(4096) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard path.popLast() == name else { issue = .invalid; parser.abortParsing(); return }
        let parent = path.last
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { text = "" }
        if parent == "Activity", ["Notes","Id"].contains(name), !value.isEmpty {
            currentActivity?.name = String(value.prefix(160))
        }
        if parent == "Lap", name == "TotalTimeSeconds", let seconds = Double(value),
           (0...31_536_000).contains(seconds), var activity = currentActivity {
            timedLaps += 1
            activity.activeSeconds = (activity.activeSeconds ?? 0) + seconds
            currentActivity = activity
        }
        if parent == "Activities", name == "Activity", var activity = currentActivity {
            if timedLaps != lapCount { activity.activeSeconds = nil }
            activity.end = track.points.count
            if activity.end > activity.start { track.activities.append(activity) }
            currentActivity = nil
        }
        if parent == "Course", name == "Name", track.name == nil, !value.isEmpty {
            track.name = value
        }
        if name == "Track" { segment += 1; return }
        guard point != nil else { return }
        switch (parent, name) {
        case ("Position", "LatitudeDegrees"): point?.lat = Double(value)
        case ("Position", "LongitudeDegrees"): point?.lon = Double(value)
        case ("Trackpoint", "AltitudeMeters"): point?.alt = Double(value).flatMap { $0.isFinite ? $0 : nil }
        case ("Trackpoint", "Time"): point?.date = seconds.date(from: value) ?? fractions.date(from: value)
        case ("HeartRateBpm", "Value"): point?.hr = Int(value).flatMap { (1...255).contains($0) ? $0 : nil }
        case ("Trackpoint", "Cadence"), ("TPX", "RunCadence"):
            point?.cadence = Int(value).flatMap { (0...255).contains($0) ? $0 : nil }
        case ("TPX", "Watts"): point?.power = Int(value).flatMap { (0...65534).contains($0) ? $0 : nil }
        case ("Track", "Trackpoint"):
            let sample = point
            point = nil
            guard let sample, let lat = sample.lat, let lon = sample.lon,
                  (-90...90).contains(lat), (-180...180).contains(lon) else { return }
            guard track.points.count < SportTrackFile.maxPoints else {
                issue = .tooLarge; parser.abortParsing(); return
            }
            track.points.append(.init(latitude: lat, longitude: lon, altitude: sample.alt,
                                      timestamp: sample.date, heartRate: sample.hr, cadence: sample.cadence,
                                      power: sample.power, segment: segment))
        default: break
        }
    }
}
