import MapKit
import SwiftData
import SwiftUI

struct PlannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var sport: Sport
    @State private var stops: [GeoSample]
    @State private var name: String
    @State private var route: RouteShape?
    @State private var stats: RouteStats?
    @State private var position: MapCameraPosition
    @State private var coordinate = ""
    @State private var query = ""
    @State private var places: [MKMapItem] = []
    @State private var option = 0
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
                    Picker("Pilihan jalan", selection: $option) {
                        Text("Utama").tag(0); Text("Alternatif 1").tag(1); Text("Alternatif 2").tag(2)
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
            .onChange(of: stops) { invalidate() }.onChange(of: sport) { invalidate() }.onChange(of: option) { invalidate() }
            .onDisappear { request?.cancel() }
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
        if let region = position.region { search.region = region }
        let term = query
        Task {
            do {
                let result = try await MKLocalSearch(request: search).start()
                guard query == term else { return }
                places = Array(result.mapItems.prefix(5))
                if places.isEmpty { error = "Tempat tidak ditemukan." }
            } catch { self.error = "Pencarian tempat memerlukan koneksi Apple Maps. Anda juga dapat memasukkan koordinat." }
        }
    }
    private func invalidate() {
        request?.cancel()
        request = nil
        route = nil
        stats = nil
        error = nil
    }
    private func calculate() {
        invalidate()
        let waypoints = stops, activity = sport, choice = option
        request = Task {
            do {
                let shape = try await RoadRouter().calculate(stops: waypoints, sport: activity, alternative: choice)
                try Task.checkCancellation()
                route = shape
                stats = RouteStats(shape.samples)
                position = .automatic
                if name.isEmpty { name = shape.name }
            } catch {
                if Task.isCancelled { return }
                self.error = "Rute belum tersedia. Periksa internet atau ubah titik singgah. \(error.localizedDescription)"
            }
            request = nil
        }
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
