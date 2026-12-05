import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The Android `BackupFile` JSON. Android ignores unknown keys, so iPhone-only fields are additive.
struct BackupFile: Codable {
    static let format = "strideway-backup"
    struct Profile: Codable {
        var gender = "MALE", heightCm = 170.0, weightKg = 70.0, age = 30, hrMax = 190, hrRest = 60, ftpWatts = 200
        var bikeWeightKg = 9.0
        var name: String? = "", bikeType: String? = "ROAD", bikeName: String? = "", bio: String? = ""
    }
    struct Privacy: Codable {
        var enabled = false, lat: Double?, lon: Double?, radiusM = 500.0
        // Android declares lat and lon without defaults, so an absent zone must be written as null.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(enabled, forKey: .enabled); try c.encode(lat, forKey: .lat)
            try c.encode(lon, forKey: .lon); try c.encode(radiusM, forKey: .radiusM)
        }
    }
    struct Activity: Codable {
        var id: Int64, sport: String, name: String, startMs: Int64
        var elapsedMs: Int64? = 0, movingMs: Int64? = 0, distanceM: Double? = 0, elevationGainM: Double? = 0
        var maxElevationM: Double? = 0, calories: Double? = 0, avgHr: Int?, maxHr: Int?
        var avgSpeedKmh: Double? = 0, maxSpeedKmh: Double? = 0, avgPower: Int?
        var trimp: Double? = 0, trimpEstimated: Bool? = false
        var polyline: String? = "", source: String? = "record", syncState: Int? = 0, description: String? = ""
        var hideStartM: Int? = 0, hideEndM: Int? = 0, hideMap: Bool? = false, effortsVersion: Int? = 0, statsVersion: Int? = 0
        var workoutId: String?
    }
    struct Point: Codable {
        var id: Int64? = 0; var activityId: Int64, timeMs: Int64, lat: Double, lon: Double
        var ele: Double? = nil, speedMps: Double? = nil, hr: Int? = nil, cadence: Int? = nil, power: Int? = nil
        var interpolated: Bool? = false, leg: Int? = 0
    }
    struct Cutoff: Codable { var limitMin: Int, stopMin: Int, speedKmh: Double }
    struct Route: Codable {
        var id: Int64, name: String, source: String, createdMs: Int64, distanceM: Double, elevationGainM: Double
        var polyline: String, prompt: String? = nil, eventCutoff: Cutoff?
        var sport: String?
        // iPhone planner data; Android ignores these keys.
        var stops: [GeoSample]?, turns: [RouteTurn]?, planner: String?, pavedFraction: Double?, ascentM: Double?
    }
    /// Android data the iPhone has no screen for, returned unchanged in the next backup.
    struct Kept: Codable {
        var sensors: [Raw] = [], places: [Raw] = [], components: [Component] = [], events: [ComponentEvent] = []
    }
    struct RoutePoint: Codable { var id: Int64? = 0; var routeId: Int64, seq: Int, lat: Double, lon: Double, ele: Double? = nil, leg: Int? = nil }
    struct Component: Codable {
        var id: Int64, type: String, label: String, installMs: Int64, kmAtInstall: Double, serviceIntervalKm: Double
        var active: Bool? = true
    }
    struct ComponentEvent: Codable { var id: Int64? = 0; var componentId: Int64, kind: String, atMs: Int64, note: String? = nil }
    /// Kept verbatim so an Android sensor or place list survives a round trip through an iPhone.
    enum Raw: Codable {
        case null, bool(Bool), number(Double), string(String), list([Raw]), object([String: Raw])
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let v = try? c.decode(Bool.self) { self = .bool(v) }
            else if let v = try? c.decode(Double.self) { self = .number(v) }
            else if let v = try? c.decode(String.self) { self = .string(v) }
            else if let v = try? c.decode([Raw].self) { self = .list(v) }
            else { self = .object(try c.decode([String: Raw].self)) }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .null: try c.encodeNil()
            case .bool(let v): try c.encode(v)
            case .number(let v): if let i = Int64(exactly: v) { try c.encode(i) } else { try c.encode(v) }
            case .string(let v): try c.encode(v)
            case .list(let v): try c.encode(v)
            case .object(let v): try c.encode(v)
            }
        }
    }

    var format = BackupFile.format
    var version = 2
    var createdMs: Int64
    var profile = Profile()
    var privacy = Privacy()
    var wheelCircumferenceM = 2.105
    var activities: [Activity] = []
    var points: [Point] = []
    var routes: [Route] = []
    var routePoints: [RoutePoint] = []
    var sensors: [Raw] = []
    var places: [Raw]? = []
    var components: [Component]? = []
    var componentEvents: [ComponentEvent]? = []
    var weeklyKm: Int?
}

enum Polyline {
    static func encode(_ points: [GeoSample]) -> String {
        var text = "", lastLat: Int64 = 0, lastLon: Int64 = 0
        func add(_ value: Int64) {
            var v = value < 0 ? ~(value << 1) : value << 1
            while v >= 0x20 { text.unicodeScalars.append(UnicodeScalar(UInt8((0x20 | (v & 0x1f)) + 63))); v >>= 5 }
            text.unicodeScalars.append(UnicodeScalar(UInt8(v + 63)))
        }
        for p in points {
            let lat = Int64((p.latitude * 1e5).rounded()), lon = Int64((p.longitude * 1e5).rounded())
            add(lat - lastLat); add(lon - lastLon)
            lastLat = lat; lastLon = lon
        }
        return text
    }
    static func thin(_ points: [GeoSample], to limit: Int = 400) -> [GeoSample] {
        guard points.count > limit else { return points }
        let step = Double(points.count - 1) / Double(limit - 1)
        return (0..<limit).map { points[Int((Double($0) * step).rounded())] }
    }
}

private func ms(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }
private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

private let partNames: [(BikePartKind, String)] = [
    (.shifter, "SHIFTER"), (.crankset, "CRANKSET"), (.bottomBracket, "BOTTOM_BRACKET"), (.pedal, "PEDAL"), (.chain, "CHAIN"),
    (.cassette, "CASSETTE"), (.rearDerailleur, "REAR_DERAILLEUR"), (.frontDerailleur, "FRONT_DERAILLEUR"),
    (.pulley, "PULLEY_WHEELS"), (.hub, "HUB"), (.rims, "RIMS"), (.spokes, "SPOKES"), (.tires, "TIRES"), (.brakes, "BRAKES"),
    (.brakeLevers, "BRAKE_LEVERS")]

extension RideJournal {
    func backup(defaults: UserDefaults = .standard, now: Date = .now) throws -> (data: Data, activities: Int, routes: Int) {
        var file = BackupFile(createdMs: ms(now))
        func int(_ key: String, _ fallback: Int) -> Int { defaults.object(forKey: key) as? Int ?? fallback }
        func double(_ key: String, _ fallback: Double) -> Double { defaults.object(forKey: key) as? Double ?? fallback }
        file.profile = .init(gender: defaults.bool(forKey: "athlete.female") ? "FEMALE" : "MALE",
                             heightCm: double("athlete.height", 170), weightKg: double("athlete.weight", 70),
                             age: int("athlete.age", 30), hrMax: int("athlete.maxHR", 190), hrRest: int("athlete.restHR", 60),
                             ftpWatts: int("athlete.ftp", 200), bikeWeightKg: double("athlete.bikeWeight", 9),
                             name: defaults.string(forKey: "athlete.name") ?? "",
                             bikeType: defaults.string(forKey: "athlete.bikeType") ?? "ROAD",
                             bikeName: defaults.string(forKey: "athlete.bike") ?? "", bio: defaults.string(forKey: "athlete.bio") ?? "")
        if let zone = defaults.data(forKey: "privacy.zone").flatMap(PrivacyZone.decode) {
            file.privacy = .init(enabled: true, lat: zone.latitude, lon: zone.longitude, radiusM: zone.radius)
        }
        file.wheelCircumferenceM = double("sensor.wheel", 2.105)
        file.weeklyKm = int("athlete.weeklyKM", 75)
        let kept = defaults.data(forKey: "backup.android").flatMap { try? JSONDecoder().decode(BackupFile.Kept.self, from: $0) }
        file.sensors = kept?.sensors ?? []; file.places = kept?.places ?? []

        let rides = try context.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.finished != nil }, sortBy: [SortDescriptor(\.started)]))
        for (index, ride) in rides.enumerated() {
            let id = Int64(index + 1), track = try samples(for: ride)
            let heights = track.compactMap(\.altitude)
            file.activities.append(.init(
                id: id, sport: ride.sport == .run ? "RUN" : "RIDE", name: ride.displayName, startMs: ms(ride.started),
                elapsedMs: max(1, Int64((ride.elapsed * 1000).rounded())), movingMs: Int64((ride.moving * 1000).rounded()), distanceM: ride.meters,
                elevationGainM: ride.ascentMeters ?? 0, maxElevationM: heights.max() ?? 0,
                avgHr: ride.averageHR.map { Int($0.rounded()) }, maxHr: track.compactMap(\.hr).max(),
                avgSpeedKmh: ride.averageSpeedKMH, maxSpeedKmh: (ride.maxSpeed ?? 0) * 3.6,
                polyline: Polyline.encode(Polyline.thin(track)), description: ride.note ?? "",
                hideStartM: ride.hideStart ?? 0, hideEndM: ride.hideEnd ?? 0, hideMap: ride.hideMap ?? false,
                workoutId: ride.workoutID?.uuidString))
            let first = track.first?.segment ?? 0
            var last = ms(ride.started)
            for (i, p) in track.enumerated() {
                // Android requires a time on every point; untimed imports are spread over the active duration.
                let spread = ride.started.addingTimeInterval(ride.elapsed * Double(i) / Double(max(1, track.count - 1)))
                last = max(last, ms(p.time ?? spread))
                file.points.append(.init(id: Int64(file.points.count + 1), activityId: id, timeMs: last, lat: p.latitude, lon: p.longitude,
                                         ele: p.altitude, hr: p.hr, cadence: p.cadence, power: p.power, leg: p.segment - first))
            }
        }
        let courses = try context.fetch(FetchDescriptor<SavedCourse>(sortBy: [SortDescriptor(\.created)]))
        for (index, course) in courses.enumerated() {
            let id = Int64(index + 1), shape = try course.read()
            file.routes.append(.init(id: id, name: course.name, source: "import", createdMs: ms(course.created), distanceM: course.meters,
                                     elevationGainM: course.ascent ?? 0, polyline: Polyline.encode(Polyline.thin(shape.samples)),
                                     eventCutoff: course.budget.map { .init(limitMin: $0.limitMinutes, stopMin: $0.stopMinutes, speedKmh: $0.speedKMH) },
                                     sport: shape.sport == .run ? "RUN" : "RIDE", stops: shape.stops, turns: shape.turns,
                                     planner: shape.source, pavedFraction: shape.pavedFraction, ascentM: course.ascent))
            for (seq, p) in shape.samples.enumerated() {
                file.routePoints.append(.init(id: Int64(file.routePoints.count + 1), routeId: id, seq: seq, lat: p.latitude,
                                              lon: p.longitude, ele: p.altitude, leg: p.segment))
            }
        }
        for (index, part) in try context.fetch(FetchDescriptor<BikePart>(sortBy: [SortDescriptor(\.installed)])).enumerated() {
            guard let kind = BikePartKind(rawValue: part.kind), let name = partNames.first(where: { $0.0 == kind })?.1 else { continue }
            let id = Int64(index + 1)
            file.components?.append(.init(id: id, type: name, label: part.label, installMs: ms(part.installed),
                                          kmAtInstall: part.initialKm, serviceIntervalKm: part.intervalKm))
            for event in part.events.sorted(by: { $0.date < $1.date }) {
                let next = Int64((file.componentEvents?.count ?? 0) + 1)
                file.componentEvents?.append(.init(id: next, componentId: id,
                    kind: event.kind == BikeMaintenance.replacement.rawValue ? "REPLACED" : "SERVICED", atMs: ms(event.date), note: event.note))
            }
        }
        // Android keeps one row per component type, so a part fitted on the iPhone supersedes its archived row.
        let fitted = Set(file.components?.map(\.type) ?? [])
        for old in kept?.components ?? [] where !fitted.contains(old.type) {
            var part = old
            part.id = Int64((file.components?.count ?? 0) + 1)
            file.components?.append(part)
            for var event in kept?.events ?? [] where event.componentId == old.id {
                event.id = Int64((file.componentEvents?.count ?? 0) + 1)
                event.componentId = part.id
                file.componentEvents?.append(event)
            }
        }
        return (try JSONEncoder().encode(file), file.activities.count, file.routes.count)
    }

    /// Replaces saved activities, routes, garage and profile, as Android's restore does.
    func restore(_ data: Data, defaults: UserDefaults = .standard) throws -> (activities: Int, routes: Int) {
        guard ride == nil else { throw StrideError("Selesaikan rekaman yang sedang berjalan sebelum restore.") }
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: data), file.format == BackupFile.format else {
            throw StrideError("File bukan backup Strideway yang valid")
        }
        let tracks = Dictionary(grouping: file.points, by: \.activityId)
        let shapes = Dictionary(grouping: file.routePoints, by: \.routeId)
        var kept = BackupFile.Kept(sensors: file.sensors, places: file.places ?? [])
        do {
            try context.delete(model: TrackPoint.self)
            try context.delete(model: Ride.self)
            try context.delete(model: SavedCourse.self)
            for part in try context.fetch(FetchDescriptor<BikePart>()) { context.delete(part) }
            for a in file.activities where (a.elapsedMs ?? 0) > 0 {
                let ride = Ride(started: date(a.startMs)), elapsed = Double(a.elapsedMs ?? 0) / 1000
                ride.finished = ride.started.addingTimeInterval(elapsed)
                ride.elapsed = elapsed
                ride.moving = Double(a.movingMs ?? 0) / 1000
                ride.meters = a.distanceM ?? 0
                ride.title = a.name
                ride.sportRaw = (a.sport == "RUN" ? Sport.run : .ride).rawValue
                ride.ascentMeters = a.elevationGainM
                ride.maxSpeed = a.maxSpeedKmh.flatMap { $0 > 0 ? $0 / 3.6 : nil }
                if let hr = a.avgHr { ride.heartRateTotal = hr; ride.heartRateSamples = 1 }
                ride.note = a.description.flatMap { $0.isEmpty ? nil : $0 }
                ride.hideStart = a.hideStartM; ride.hideEnd = a.hideEndM; ride.hideMap = a.hideMap
                ride.workoutID = a.workoutId.flatMap(UUID.init(uuidString:))
                context.insert(ride)
                var leg: Int?
                for p in tracks[a.id] ?? [] {
                    let sample = GeoSample(latitude: p.lat, longitude: p.lon, altitude: p.ele, time: date(p.timeMs),
                                           hr: p.hr, cadence: p.cadence, power: p.power)
                    context.insert(TrackPoint(ride: ride, sample: sample, startsSegment: p.leg != leg || ride.pointCount == 0))
                    ride.pointCount += 1
                    leg = p.leg
                }
            }
            for r in file.routes {
                let samples = (shapes[r.id] ?? []).sorted { $0.seq < $1.seq }.map {
                    GeoSample(latitude: $0.lat, longitude: $0.lon, altitude: $0.ele, segment: $0.leg ?? 0)
                }
                guard samples.count > 1 else { continue }
                let cutoff = r.eventCutoff.map { EventBudget(limitMinutes: $0.limitMin, stopMinutes: $0.stopMin, speedKMH: $0.speedKmh) }
                let course = try SavedCourse(shape: RouteShape(name: r.name, sport: r.sport == "RUN" ? .run : .ride, samples: samples,
                                                               stops: r.stops ?? [], source: r.planner ?? "Backup",
                                                               pavedFraction: r.pavedFraction, turns: r.turns), budget: cutoff?.isValid == true ? cutoff : nil)
                course.created = date(r.createdMs)
                // An iPhone route keeps the totals it was saved with instead of ones recomputed from its points.
                if r.planner != nil { course.meters = r.distanceM; course.ascent = r.ascentM ?? course.ascent }
                context.insert(course)
            }
            let events = Dictionary(grouping: file.componentEvents ?? [], by: \.componentId)
            for c in file.components ?? [] {
                guard c.active != false, let kind = partNames.first(where: { $0.1 == c.type })?.0 else { kept.components.append(c); continue }
                let part = BikePart(kind: kind, installed: date(c.installMs), initialKm: c.kmAtInstall, intervalKm: c.serviceIntervalKm)
                context.insert(part)
                for e in events[c.id] ?? [] {
                    let service = BikeService(e.kind == "REPLACED" ? .replacement : .service, date: date(e.atMs))
                    service.part = part
                    service.note = e.note
                    context.insert(service)
                }
            }
            let stored = Set(kept.components.map(\.id))
            kept.events = (file.componentEvents ?? []).filter { stored.contains($0.componentId) }
            try context.save()
            // A route armed before the restore no longer exists among the saved routes.
            var next = plan
            next.route = nil; next.budget = nil
            try configure(next)
        } catch {
            context.rollback()
            throw StrideError("Restore gagal. Data di iPhone ini tidak diubah.")
        }
        let p = file.profile
        defaults.set(p.gender == "FEMALE", forKey: "athlete.female")
        defaults.set(p.heightCm, forKey: "athlete.height"); defaults.set(p.weightKg, forKey: "athlete.weight")
        defaults.set(p.age, forKey: "athlete.age"); defaults.set(p.hrMax, forKey: "athlete.maxHR")
        defaults.set(p.hrRest, forKey: "athlete.restHR"); defaults.set(p.ftpWatts, forKey: "athlete.ftp")
        defaults.set(p.bikeWeightKg, forKey: "athlete.bikeWeight"); defaults.set(p.name ?? "", forKey: "athlete.name")
        defaults.set(p.bikeType ?? "ROAD", forKey: "athlete.bikeType"); defaults.set(p.bikeName ?? "", forKey: "athlete.bike")
        defaults.set(p.bio ?? "", forKey: "athlete.bio")
        if let weekly = file.weeklyKm { defaults.set(weekly, forKey: "athlete.weeklyKM") }
        defaults.set(file.wheelCircumferenceM, forKey: "sensor.wheel")
        var zone = Data()
        if file.privacy.enabled, let lat = file.privacy.lat, let lon = file.privacy.lon {
            zone = (try? JSONEncoder().encode(PrivacyZone(latitude: lat, longitude: lon, radius: file.privacy.radiusM))) ?? Data()
        }
        defaults.set(zone, forKey: "privacy.zone")
        defaults.removeObject(forKey: "home.eventID")
        defaults.set(try? JSONEncoder().encode(kept), forKey: "backup.android")
        return (file.activities.filter { ($0.elapsedMs ?? 0) > 0 }.count, try context.fetchCount(FetchDescriptor<SavedCourse>()))
    }
}

private struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data = Data()
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupSettings: View {
    let journal: RideJournal
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: Data?
    @State private var summary = ""
    @State private var status: String?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                Text("Backup menyimpan aktivitas, rute, profil atlet, Privacy Zone dan garasi ke satu file JSON yang juga bisa dibuka Strideway Android. Kunci API dan token Mapbox tidak ikut tersimpan.")
                Button("Buat backup") {
                    do {
                        let result = try journal.backup()
                        summary = "\(result.activities) aktivitas, \(result.routes) rute"
                        document = BackupDocument(data: result.data); exporting = true
                    } catch { report("Backup gagal: " + error.localizedDescription, failed: true) }
                }
                .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                              defaultFilename: "strideway-backup-" + Date.now.formatted(.iso8601.year().month().day())) { result in
                    switch result {
                    case .success: report("Backup tersimpan: " + summary + ".", failed: false)
                    case .failure(let error): report("Backup gagal: " + error.localizedDescription, failed: true)
                    }
                }
                Button("Restore") { importing = true }
                    .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, .data]) { result in
                        do {
                            let url = try result.get()
                            let scoped = url.startAccessingSecurityScopedResource()
                            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                            guard size <= 256 << 20 else { throw StrideError("File backup lebih besar dari 256 MB.") }
                            pending = try Data(contentsOf: url)
                        } catch { report("Restore gagal: " + error.localizedDescription, failed: true) }
                    }
                if let status { Text(status).foregroundStyle(failed ? Color.red : Color.green) }
            } footer: {
                Text("Di Android, buka You → Pengaturan → Backup & restore untuk membuat atau memulihkan file yang sama. Foto, rencana latihan dan riwayat Coach tidak termasuk.")
            }
        }
        .navigationTitle("Backup & restore")
        .alert("Ganti data dengan backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Ganti data", role: .destructive) {
                guard let data = pending else { return }
                do {
                    let result = try journal.restore(data)
                    report("Restore selesai: \(result.activities) aktivitas, \(result.routes) rute.", failed: false)
                } catch { report(error.localizedDescription, failed: true) }
            }
            Button("Batal", role: .cancel) {}
        } message: {
            Text("Semua aktivitas, rute dan garasi di iPhone ini akan dihapus lalu diganti isi file backup. Tindakan ini tidak bisa dibatalkan.")
        }
    }

    private func report(_ text: String, failed: Bool) { status = text; self.failed = failed }
}
