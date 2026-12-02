import Foundation

extension TrackDocuments {
    static func tcx(ride: Ride, samples: [GeoSample]) throws -> Data {
        guard !samples.isEmpty, samples.allSatisfy({ $0.time != nil }) else {
            throw StrideError("Ekspor TCX memerlukan waktu pada setiap titik. Gunakan GPX untuk lintasan tanpa waktu.")
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let start = iso.string(from: ride.started)
        let title = ride.displayName.replacingOccurrences(of: "&",with: "&amp;")
            .replacingOccurrences(of: "<",with: "&lt;").replacingOccurrences(of: ">",with: "&gt;")
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" xmlns:ns3="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
        <Activities><Activity Sport="\(ride.sport == .ride ? "Biking" : "Running")"><Id>\(start)</Id>
        <Lap StartTime="\(start)"><TotalTimeSeconds>\(ride.elapsed)</TotalTimeSeconds><DistanceMeters>\(ride.meters)</DistanceMeters><Calories>0</Calories><Intensity>Active</Intensity><TriggerMethod>Manual</TriggerMethod>
        """
        var segment: Int?
        for p in samples {
            if segment != p.segment {
                if segment != nil { xml += "</Track>" }
                xml += "<Track>"
                segment = p.segment
            }
            xml += "<Trackpoint><Time>\(iso.string(from: p.time!))</Time><Position><LatitudeDegrees>\(p.latitude)</LatitudeDegrees><LongitudeDegrees>\(p.longitude)</LongitudeDegrees></Position>"
            if let h = p.altitude { xml += "<AltitudeMeters>\(h)</AltitudeMeters>" }
            if let hr = p.hr { xml += "<HeartRateBpm><Value>\(hr)</Value></HeartRateBpm>" }
            if let rpm = p.cadence, ride.sport == .ride { xml += "<Cadence>\(rpm)</Cadence>" }
            if p.power != nil || (p.cadence != nil && ride.sport == .run) {
                xml += "<Extensions><ns3:TPX>"
                if let rpm = p.cadence, ride.sport == .run { xml += "<ns3:RunCadence>\(rpm)</ns3:RunCadence>" }
                if let w = p.power { xml += "<ns3:Watts>\(w)</ns3:Watts>" }
                xml += "</ns3:TPX></Extensions>"
            }
            xml += "</Trackpoint>"
        }
        return Data((xml + "</Track></Lap><Notes>" + title + "</Notes></Activity></Activities></TrainingCenterDatabase>").utf8)
    }
}
