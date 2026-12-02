import MapKit
import SwiftData
import SwiftUI

struct PlannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(MapboxAccess.self) private var access
    @AppStorage("map.base") private var base = BaseMap.standard
    @State private var sport: Sport
    @State private var stops: [GeoSample]
    @State private var name: String
    @State private var route: RouteShape?
    @State private var stats: RouteStats?
    @State private var mapboxViewport: MKCoordinateRegion?
    @State private var searchID = UUID()
    @State private var position: MapCameraPosition
    @State private var coordinate = ""
    @State private var query = ""
    @State private var places: [MKMapItem] = []
    private struct Option: Identifiable {
        let id: Int
        let shape: RouteShape
        let stats: RouteStats
    }
    @State private var options: [Option] = []
    @State private var chosen = 0
    @State private var sort = "Jarak"
    private var ranked: [Option] {
        options.sorted { a,b in
            switch sort {
            case "Aspal": return (a.shape.pavedFraction ?? -1) > (b.shape.pavedFraction ?? -1)
            case "Tanjakan": return (a.stats.ascent ?? .infinity) < (b.stats.ascent ?? .infinity)
            default: return a.stats.meters < b.stats.meters
            }
        }
    }
    @State private var request: Task<Void, Never>?
    @State private var error: String?

    let editing: SavedCourse?

    init(initial: RouteShape? = nil, editing: SavedCourse? = nil) {
        self.editing = editing
        _sport = State(initialValue: initial?.sport ?? .ride)
        _stops = State(initialValue: initial?.stops ?? [])
        _name = State(initialValue: initial?.name ?? "")
        let center = initial?.stops.first?.coordinate ?? CLLocationCoordinate2D(latitude: -6.1751, longitude: 106.8249)
        _position = State(initialValue: .region(.init(center: center, latitudinalMeters: 6000, longitudinalMeters: 6000)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if base.mapboxStyle != nil, access.token != nil {
                            RouteTileMap(base: base, segments: route?.sections ?? [], stops: stops, onTap: append,
                                         onViewportChange: { mapboxViewport = $0 })
                        } else {
                            waypointMap
                        }
                    }
                    .frame(height: 220).listRowInsets(EdgeInsets())
                    Text("Ketuk peta atau masukkan koordinat untuk menambah titik sesuai urutan.").font(.footnote)
                    Picker("Olahraga", selection: $sport) { ForEach(Sport.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                }
                Section("Tambah titik") {
                    HStack {
                        TextField("Lintang, bujur", text: $coordinate).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().accessibilityLabel("Lintang dan bujur")
                        Button("Tambah") { addCoordinate() }.buttonStyle(.borderless)
                    }
                    HStack {
                        TextField("Cari tempat", text: $query).onSubmit { search() }
                        Button("Cari") { search() }.buttonStyle(.borderless).disabled(query.isEmpty)
                    }
                    ForEach(places, id: \.self) { place in
                        Button(place.name ?? "Lokasi") { append(place.placemark.coordinate); places = [] }
                    }
                }
                Section("Titik singgah · \(stops.count)/16") {
                    ForEach(stops.indices, id: \.self) { index in
                        HStack {
                            Text("\(index + 1)").bold().frame(minWidth: 20)
                            Text(String(format: "%.5f, %.5f", stops[index].latitude, stops[index].longitude))
                                .font(.caption.monospacedDigit())
                            Spacer()
                            Button { stops.swapAt(index, index - 1) } label: { Image(systemName: "arrow.up") }
                                .disabled(index == 0).accessibilityLabel("Naikkan titik \(index + 1)")
                            Button { stops.swapAt(index, index + 1) } label: { Image(systemName: "arrow.down") }
                                .disabled(index == stops.count - 1).accessibilityLabel("Turunkan titik \(index + 1)")
                            Button { stops.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                .accessibilityLabel("Hapus titik \(index + 1)")
                        }.buttonStyle(.borderless)
                    }
                    if stops.count >= 2 { Button("Balik urutan") { stops.reverse() } }
                }
                Section {
                    if options.count > 1 {
                        Picker("Urutkan", selection: $sort) {
                            ForEach(["Jarak","Tanjakan","Aspal"], id: \.self) { Text($0).tag($0) }
                        }.pickerStyle(.segmented)
                        ForEach(ranked) { value in
                            Button { choose(value) } label: {
                                Label(RideFormat.km(value.stats.meters) + " · " + RideFormat.ascent(value.stats.ascent) + " · aspal " +
                                      (value.shape.pavedFraction.map { RideFormat.number($0*100,digits:0) + "%" } ?? "—"),
                                      systemImage: value.id == chosen ? "checkmark.circle.fill" : "circle")
                            }
                        }
                    }
                    Button { calculate() } label: { Label("Hitung rute jalan", systemImage: "arrow.triangle.turn.up.right.diamond") }
                        .disabled(stops.count < 2 || request != nil)
                    if request != nil { ProgressView("Menghubungi BRouter…") }
                    if let error { Text(error).foregroundStyle(.secondary) }
                } footer: {
                    Text("Hitung rute mengirim titik terpilih ke BRouter melalui internet. Saat offline, buka rute tersimpan atau impor berkas.")
                }
                if let stats {
                    Section("Hasil rute") {
                        LabeledContent("Jarak", value: RideFormat.km(stats.meters))
                        LabeledContent("Total naik", value: RideFormat.ascent(stats.ascent))
                        ElevationChart(stats: stats)
                        TextField("Nama rute", text: $name)
                        Button("Simpan rute") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle("Rencanakan rute").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Tutup") { dismiss() } } }
            .onChange(of: stops) { invalidate() }.onChange(of: sport) { invalidate() }
            .onDisappear { request?.cancel() }
        }
    }

    private var waypointMap: some View {
        MapReader { reader in
            Map(position: $position) {
                if let route {
                    MapPolyline(coordinates: route.samples.map(\.coordinate)).stroke(Color.signal, lineWidth: 4)
                }
                ForEach(stops.indices, id: \.self) { i in
                    Marker("\(i + 1)", coordinate: stops[i].coordinate).tint(Color.signal)
                }
            }
            .mapControls { MapCompass(); MapScaleView() }
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                if let c = reader.convert(tap.location, from: .local) { append(c) }
            })
        }
    }

    private func append(_ c: CLLocationCoordinate2D) {
        guard stops.count < 16 else { error = "Maksimal 16 titik singgah."; return }
        stops.append(.init(latitude: c.latitude, longitude: c.longitude))
        if stops.count == 1 { position = .region(.init(center: c, latitudinalMeters: 2500, longitudinalMeters: 2500)) }
    }
    private func addCoordinate() {
        let parts = coordinate.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              CLLocationCoordinate2DIsValid(.init(latitude: lat, longitude: lon)) else {
            error = "Gunakan lintang dan bujur seperti -6.1751, 106.8249."; return
        }
        append(.init(latitude: lat, longitude: lon))
        coordinate = ""
    }
    private func search() {
        let search = MKLocalSearch.Request()
        search.naturalLanguageQuery = query
        let useMapbox = base.mapboxStyle != nil && access.token != nil
        let visible = useMapbox ? mapboxViewport ?? position.region : nil
        if let region = visible ?? position.region { search.region = region }
        if #available(iOS 18.0, *), visible != nil { search.regionPriority = .required }
        let term = query
        let id = UUID()
        searchID = id
        places = []
        error = nil
        Task {
            do {
                let result = try await MKLocalSearch(request: search).start()
                guard query == term, id == searchID else { return }
                let items = result.mapItems.filter { item in
                    visible?.containsPlace(item.placemark.coordinate) ?? true
                }
                places = Array(items.prefix(5))
                if places.isEmpty { error = "Tempat tidak ditemukan. Perluas area peta atau ubah pencarian." }
            } catch {
                guard query == term, id == searchID else { return }
                self.error = (error as? MKError)?.code == .placemarkNotFound
                    ? "Tempat tidak ditemukan. Perluas area peta atau ubah pencarian."
                    : "Pencarian tempat memerlukan koneksi Apple Maps. Anda juga dapat memasukkan koordinat."
            }
        }
    }
    private func invalidate() {
        request?.cancel()
        request = nil
        options = []
        route = nil
        stats = nil
        error = nil
    }
    private func calculate() {
        invalidate()
        let waypoints = stops, activity = sport
        request = Task {
            do {
                let router = RoadRouter()
                for i in 0..<3 {
                    let shape: RouteShape
                    do { shape = try await router.calculate(stops: waypoints, sport: activity, alternative: i) }
                    catch { if i == 0 { throw error }; break }
                    try Task.checkCancellation()
                    let candidate = Option(id:i, shape:shape, stats:RouteStats(shape.samples))
                    let duplicate = options.contains { existing in
                        guard abs(existing.stats.meters-candidate.stats.meters) <= max(50,candidate.stats.meters*0.01) else { return false }
                        let old = existing.shape.samples, new = shape.samples
                        return (0...10).allSatisfy { old[$0*(old.count-1)/10].meters(to:new[$0*(new.count-1)/10]) < 100 }
                    }
                    if !duplicate {
                        options.append(candidate)
                        if options.count == 1 { choose(candidate) }
                    }
                }
                try Task.checkCancellation()
            } catch {
                if Task.isCancelled { return }
                self.error = "Rute belum tersedia. Periksa internet atau ubah titik singgah. \(error.localizedDescription)"
            }
            request = nil
        }
    }
    private func choose(_ value: Option) {
        chosen = value.id; route = value.shape; stats = value.stats; position = .automatic
        if name.isEmpty { name = value.shape.name }
    }
    private func save() {
        guard var shape = route else { return }
        shape.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        do {
            try context.transaction {
                if let editing, let stats {
                    editing.geometry = try JSONEncoder().encode(shape)
                    editing.name = shape.name
                    editing.sportRaw = shape.sport.rawValue
                    editing.meters = stats.meters
                    editing.ascent = stats.ascent
                } else {
                    context.insert(try SavedCourse(shape: shape))
                }
            }
            dismiss()
        } catch { self.error = "Rute gagal disimpan ke perangkat." }
    }
}


extension MKCoordinateRegion {
    init(southwest: CLLocationCoordinate2D, northeast: CLLocationCoordinate2D) {
        let delta = northeast.longitude - southwest.longitude
        let width = min(360, delta < 0 ? delta + 360 : delta)
        let midpoint = southwest.longitude + width / 2
        let longitude = midpoint - 360 * floor((midpoint + 180) / 360)
        self.init(center: .init(latitude: (southwest.latitude + northeast.latitude) / 2, longitude: longitude),
                  span: .init(latitudeDelta: northeast.latitude - southwest.latitude, longitudeDelta: width))
    }

    func containsPlace(_ point: CLLocationCoordinate2D) -> Bool {
        let delta = abs(point.longitude - center.longitude)
        return abs(point.latitude - center.latitude) <= span.latitudeDelta / 2 &&
            min(delta, 360 - delta) <= span.longitudeDelta / 2
    }
}
