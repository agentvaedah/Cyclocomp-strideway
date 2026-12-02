import CoreLocation
import UniformTypeIdentifiers

enum TrackDocuments {
    static let maxBytes = 12 * 1024 * 1024
    static let maxPoints = 60_000
    static var types: [UTType] {
        ["gpx", "tcx", "fit"].map { UTType(filenameExtension: $0) ?? UTType(importedAs: "id.web.strideway.\($0)") }
    }

    static func read(_ url: URL, sport: Sport) async throws -> RouteShape {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard (size ?? 0) <= maxBytes else { throw StrideError("Berkas melebihi batas 12 MB.") }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
            return try decode(data, extension: url.pathExtension, fallback: url.deletingPathExtension().lastPathComponent, sport: sport)
        }.value
    }

    static func decode(_ data: Data, extension ext: String, fallback: String, sport: Sport) throws -> RouteShape {
        guard data.count <= maxBytes else { throw StrideError("Berkas melebihi batas 12 MB.") }
        var points: [GeoSample]
        var name: String?
        var activities: [FileActivity]?
        var activity = sport
        switch ext.lowercased() {
        case "gpx":
            let file = GPXReader()
            try file.parse(data)
            points = file.points
            name = file.title
            activity = file.sport ?? sport
        case "fit", "tcx":
            let file = try SportTrackFile.decode(data, fileExtension: ext)
            guard file.points.count <= maxPoints else { throw StrideError("Batas lintasan 60.000 titik.") }
            name = file.name ?? (file.activities.count == 1 ? file.activities.first?.name : nil)
            activities = file.activities.isEmpty ? nil : file.activities
            activity = file.sport.flatMap(Sport.init(rawValue:)) ?? sport
            points = file.points.map {
                GeoSample(latitude: $0.latitude, longitude: $0.longitude, altitude: $0.altitude,
                          time: $0.timestamp, hr: $0.heartRate, cadence: $0.cadence, power: $0.power, segment: $0.segment)
            }
        default: throw StrideError("Pilih berkas GPX, TCX atau FIT.")
        }
        guard points.count >= 2, points.allSatisfy({ CLLocationCoordinate2DIsValid($0.coordinate) }) else {
            throw StrideError("Lintasan membutuhkan sedikitnya dua titik GPS yang valid.")
        }
        return RouteShape(name: String((name?.isEmpty == false ? name! : fallback).prefix(160)),
                          sport: activity, samples: points, stops: [], source: ext.uppercased(), activities: activities)
    }

    static func gpx(name: String, samples: [GeoSample], sport: Sport? = nil) -> Data {
        let title = name.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><gpx version=\"1.1\" creator=\"Strideway\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>\(title)</name>"
        if let sport { xml += "<type>\(sport == .run ? "running" : "cycling")</type>" }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var segment: Int?
        for p in samples {
            if segment != p.segment {
                if segment != nil { xml += "</trkseg>" }
                xml += "<trkseg>"
                segment = p.segment
            }
            xml += "<trkpt lat=\"\(p.latitude)\" lon=\"\(p.longitude)\">"
            if let h = p.altitude { xml += "<ele>\(h)</ele>" }
            if let time = p.time { xml += "<time>\(iso.string(from: time))</time>" }
            xml += "</trkpt>"
        }
        if segment != nil { xml += "</trkseg>" }
        return Data((xml + "</trk></gpx>").utf8)
    }
}

private final class GPXReader: NSObject, XMLParserDelegate {
    var points: [GeoSample] = []
    var title: String?
    var sport: Sport?
    private var stack: [String] = []
    private var text = ""
    private var current: GeoSample?
    private var segment = 0
    private var failure: StrideError?
    private let iso = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    func parse(_ data: Data) throws {
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        guard parser.parse(), failure == nil else { throw failure ?? StrideError("XML GPX rusak atau tidak didukung.") }
    }

    private func fail(_ p: XMLParser, _ message: String) {
        failure = StrideError(message)
        p.abortParsing()
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        let parent = stack.last
        stack.append(element)
        text = ""
        if stack.count == 1 && element != "gpx" { fail(parser, "Dokumen ini bukan GPX."); return }
        if stack.count > 64 { fail(parser, "Struktur GPX terlalu dalam."); return }
        if element == "trkseg" || element == "rte" { segment += 1 }
        if (element == "trkpt" && parent == "trkseg") || (element == "rtept" && parent == "rte") {
            guard let lat = Double(attributes["lat"] ?? ""), let lon = Double(attributes["lon"] ?? ""),
                  CLLocationCoordinate2DIsValid(.init(latitude: lat, longitude: lon)) else {
                fail(parser, "Koordinat GPX tidak valid."); return
            }
            current = GeoSample(latitude: lat, longitude: lon, segment: segment)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if text.count < 4096 { text += string.prefix(4096) }
    }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        fail(parser, "Deklarasi entitas tidak didukung.")
    }
    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        _ = stack.popLast()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element.lowercased() {
        case "name" where title == nil && ["trk", "rte", "metadata"].contains(stack.last ?? ""):
            title = String(value.prefix(160))
        case "type" where sport == nil && ["trk", "rte"].contains(stack.last ?? ""):
            switch value.lowercased() {
            case "cycling", "biking", "bicycling", "ride": sport = .ride
            case "running", "run": sport = .run
            default: break
            }
        case "ele":
            if let h = Double(value), h.isFinite { current?.altitude = h }
        case "time": current?.time = iso.date(from: value) ?? fractional.date(from: value)
        case "hr": current?.hr = Int(value)
        case "cad": current?.cadence = Int(value)
        case "power": current?.power = Int(value)
        case "trkpt", "rtept":
            if let current { points.append(current) }
            current = nil
            if points.count > TrackDocuments.maxPoints { fail(parser, "Batas lintasan 60.000 titik.") }
        default: break
        }
        text = ""
    }
}
