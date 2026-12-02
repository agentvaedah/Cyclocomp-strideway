import MapKit
import SwiftData
import SwiftUI

struct RoutesView: View {
    private struct HeatKey: Equatable { let zone: Data; let ids: [UUID] }
    private enum Sheet: String, Identifiable {
        case routes, planner, layers, weather, imported, elevation, ai
        var id: Self { self }
    }
    let journal: RideJournal
    @Environment(AppNav.self) private var nav
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedCourse.created, order: .reverse) private var routes: [SavedCourse]
    @Query(filter: #Predicate<Ride> { $0.finished != nil }) private var rides: [Ride]
    @AppStorage("map.base") private var base = BaseMap.standard
    @AppStorage("map.lanes") private var lanes = false
    @AppStorage("map.poi") private var poi = true
    @AppStorage("privacy.zone") private var zone = Data()
    @State private var personal = false
    @State private var heat: [TrackSegment] = []
    @State private var visible = [TrackSegment]()
    @State private var revision = UUID()
    @State private var focus: MapFocus?
    @State private var center = CLLocationCoordinate2D(latitude: -6.2, longitude: 106.8456)
    @State private var location = MapLocation()
    @State private var tilted = false
    @State private var sheet: Sheet?
    @State private var sport = Sport.ride
    @State private var importing = false
    @State private var working = false
    @State private var error: String?
    @State private var imported: RouteShape?
    @State private var selectedActivity = 0
    @State private var draftName = ""
    @State private var selected: SavedCourse?
    @State private var plannerSeed: RouteShape?
    @State private var stats: RouteStats?
    @State private var search = ""
    @State private var places: [MKMapItem] = []
    @State private var searchTask: Task<Void,Never>?
    @State private var deleteTarget: SavedCourse?
    @State private var drawing = false
    @State private var pins: [GeoSample] = []
    @State private var drawn: RouteShape?
    @State private var drawTask: Task<Void,Never>?
    @State private var drawName = ""

    var body: some View {
        NavigationStack {
            ZStack {
                ExploreMap(base: base, pitched: tilted, cycleLanes: lanes, showPOI: poi,
                           geometry: (personal ? heat : []) + visible, revision: revision, focus: focus,
                           onTap: addPin, onMove: { center = $0 }, onError: { error = $0 })
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Menu {
                            ForEach(Sport.allCases) { item in Button(item == .ride ? "Ride" : "Run") { sport = item } }
                        } label: { Image(systemName: sport.icon) }.accessibilityLabel("Olahraga")
                        TextField("Cari lokasi", text: $search).onSubmit(searchPlaces).submitLabel(.search)
                        Button(action: searchPlaces) { Image(systemName: "magnifyingglass") }.accessibilityLabel("Cari lokasi")
                    }.padding(12).background(Color.panel, in: Capsule())
                    if !places.isEmpty {
                        VStack(alignment: .leading) {
                            ForEach(places, id: \.self) { place in
                                Button(place.name ?? "Lokasi") {
                                    let p = place.placemark.coordinate
                                    focus = MapFocus(points: [p])
                                    plannerSeed = RouteShape(name: place.name ?? "", sport: sport, samples: [], stops: [.init(latitude: p.latitude, longitude: p.longitude)], source: "")
                                    search = place.name ?? ""; places = []
                                }
                            }
                        }.strideCard()
                    }
                    ScrollView(.horizontal) {
                        HStack {
                            if stats != nil { mapButton("Profil elevasi") { sheet = .elevation } }
                            mapButton("Rute") { sheet = .routes }
                            mapButton("Rencana rute") { sheet = .planner }
                            mapButton("Impor") { importing = true }
                            mapButton("AI Route") { sheet = .ai }
                        }
                    }.scrollIndicators(.hidden)
                    Spacer()
                    HStack { Spacer(); VStack(spacing: 6) {
                        control("cloud.sun", "Cuaca") { sheet = .weather }
                        control("square.3.layers.3d", "Lapisan peta") { sheet = .layers }
                        control("view.3d", tilted ? "Tampilan 2D" : "Tampilan 3D") { tilted.toggle() }
                        control("location", "Lokasi sekarang", location.locate)
                        control("pencil", "Gambar rute sendiri") { drawing.toggle(); clearDrawing() }
                    } }
                    Spacer()
                    if let error {
                        HStack { Text(error); Spacer(); Button("Tutup") { self.error = nil } }.strideCard()
                    }
                    if working { ProgressView("Membaca lintasan…").strideCard() }
                    if drawing { drawPanel }
                    else if let selected {
                        HStack {
                            VStack(alignment: .leading) { Text(selected.name).font(BrandFont.heading); Text(RideFormat.km(selected.meters)) }
                            Spacer()
                            Button("Navigasi") { use(selected) }
                            Button("Tutup") { self.selected = nil; updateGeometry(nil) }
                        }.strideCard()
                    }
                }.padding(12)
            }.toolbar(.hidden, for: .navigationBar)
            .task(id: personal ? HeatKey(zone: zone, ids: rides.map(\.id)) : nil) {
                heat = personal ? rides.flatMap { (try? journal.visiblePath(for: $0,zone: zone)) ?? [] } : []
                revision = UUID()
            }
            .onChange(of: sport) { _,current in
                plannerSeed?.sport = current
                if drawing { refreshDrawing() }
            }
            .onChange(of: location.focus?.id) { _,_ in focus = location.focus }
            .onChange(of: nav.tab) { _,tab in if tab != .routes { sheet = nil } }
            .onChange(of: location.message) { _,v in if let v { error = v; location.message = nil } }
            .sheet(item: $sheet, content: modal)
            .fileImporter(isPresented: $importing, allowedContentTypes: TrackDocuments.types) { result in
                guard case .success(let url) = result else { return }
                Task {
                    working = true; defer { working = false }
                    do {
                        let shape = try await TrackDocuments.read(url, sport: sport)
                        imported = shape; selectedActivity = 0; draftName = shape.name; sheet = .imported
                    } catch { self.error = "Impor gagal. " + error.localizedDescription }
                }
            }
        }
    }

    @ViewBuilder private func modal(_ value: Sheet) -> some View {
        switch value {
        case .ai:
            AIRouteView(sport: sport) { shape in
                imported = shape; draftName = shape.name; sheet = .imported
            }
        case .planner:
            PlannerView(initial: plannerSeed ?? .init(name: "", sport: sport, samples: [], stops: [], source: ""))
        case .weather:
            NavigationStack { WeatherView(point: center).toolbar { Button("Tutup") { sheet = nil } } }
        case .elevation:
            if let stats { NavigationStack { ElevationChart(stats: stats).padding().toolbar { Button("Tutup") { sheet = nil } } }.presentationDetents([.medium]) }
        case .routes:
            NavigationStack {
                List {
                    if routes.isEmpty { Text("Belum ada rute. Impor GPX/TCX/FIT dari panitia event atau buat rencana rute.") }
                    ForEach(routes) { route in
                        VStack(alignment: .leading) {
                            NavigationLink { CourseDetail(course: route, journal: journal) } label: {
                                VStack(alignment: .leading) { Text(route.name).font(BrandFont.heading); Text(RideFormat.km(route.meters)) }
                            }
                            HStack { Button("Lihat") { display(route) }; Button("Navigasi") { use(route) }; Button("Hapus", role: .destructive) { deleteTarget = route } }.buttonStyle(.borderless)
                        }
                    }
                }.navigationTitle("Rute tersimpan").toolbar { Button("Tutup") { sheet = nil } }
                .confirmationDialog("Hapus rute?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
                    Button("Hapus", role: .destructive) {
                        guard let target = deleteTarget else { return }
                        do {
                            let id = target.id
                            try context.transaction { context.delete(target) }
                            if selected?.id == id { selected = nil; updateGeometry(nil) }
                        } catch { self.error = "Rute gagal dihapus."; sheet = nil }
                        deleteTarget = nil
                    }
                }
            }.presentationDetents([.medium,.large])
        case .layers:
            NavigationStack {
                Form {
                    Picker("Peta dasar", selection: $base) { ForEach(BaseMap.allCases,id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline)
                    if base == .standard { Toggle("Tempat menarik", isOn: $poi) }
                    Toggle("Jalur sepeda CyclOSM", isOn: $lanes)
                    Toggle("Heatmap pribadi", isOn: $personal)

                }.navigationTitle("Lapisan peta").toolbar { Button("Tutup") { sheet = nil } }
            }.presentationDetents([.medium,.large])
        case .imported:
            NavigationStack {
                if let shape = imported {
                    Form {
                        TextField("Nama rute", text: $draftName)
                        LabeledContent("Jarak", value: RideFormat.km(RouteStats(shape.samples).meters))
                        Button("Simpan & navigasi") { saveImport(navigate: true) }
                        Button("Simpan rute") { saveImport(navigate: false) }
                        if let workouts = shape.activities, workouts.count > 1 {
                            Picker("Aktivitas untuk disimpan di Home", selection: $selectedActivity) {
                                ForEach(Array(workouts.enumerated()), id: \.offset) { index, workout in
                                    Text(workout.name ?? "Aktivitas " + String(index+1)).tag(index)
                                }
                            }
                        }
                        if shape.samples.compactMap(\.time).count > 1 {
                            Button("Simpan sebagai aktivitas di Home") {
                                do {
                                    var activeSeconds: Double?
                                    var copy = shape; copy.name = draftName.isEmpty ? shape.name : draftName
                                    if let workouts = shape.activities, workouts.indices.contains(selectedActivity) {
                                        let workout = workouts[selectedActivity]
                                        activeSeconds = workout.activeSeconds
                                        copy.samples = Array(shape.samples[workout.start..<workout.end])
                                        copy.sport = workout.sport.flatMap(Sport.init(rawValue:)) ?? sport
                                        if workouts.count > 1 { copy.name = workout.name ?? copy.name }
                                    }
                                    try journal.importActivity(copy, activeSeconds: activeSeconds)
                                    imported = nil; sheet = nil; nav.tab = .home
                                } catch { self.error = error.localizedDescription; sheet = nil }
                            }
                        }
                    }.navigationTitle("Impor " + shape.source).toolbar { Button("Buang") { imported = nil; sheet = nil } }
                }
            }.presentationDetents([.medium,.large])
        }
    }

    private var drawPanel: some View {
        VStack(alignment: .leading) {
            Text("Gambar rute sendiri · \(pins.count) titik").font(BrandFont.heading)
            if let drawn { Text(RideFormat.km(RouteStats(drawn.samples).meters)) }
            if drawTask != nil { ProgressView("Mengikuti jalan…") }
            TextField("Nama rute", text: $drawName)
            HStack {
                Button("Urungkan") { if !pins.isEmpty { pins.removeLast(); refreshDrawing() } }.disabled(pins.isEmpty)
                Button("Simpan") {
                    guard var drawn else { return }
                    drawn.name = drawName.trimmingCharacters(in: .whitespacesAndNewlines)
                    do {
                        let route = try SavedCourse(shape: drawn)
                        try context.transaction { context.insert(route) }
                        drawing = false; clearDrawing(); display(route)
                    } catch { self.error = error.localizedDescription }
                }.disabled(drawn == nil || drawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Tutup") { drawing = false; clearDrawing() }
            }
        }.strideCard()
    }
    private func clearDrawing() { drawTask?.cancel(); drawTask = nil; drawn = nil; pins = []; drawName = ""; selected = nil; updateGeometry(nil) }
    private func addPin(_ point: CLLocationCoordinate2D) {
        guard drawing else { return }
        guard pins.count < 16 else { error = "Maksimal 16 titik singgah."; return }
        pins.append(.init(latitude: point.latitude, longitude: point.longitude)); refreshDrawing()
    }
    private func refreshDrawing() {
        drawTask?.cancel(); drawTask = nil; drawn = nil; updateGeometry(nil)
        guard pins.count >= 2 else { return }
        let stops = pins, activity = sport
        drawTask = Task {
            do {
                let shape = try await RoadRouter().calculate(stops: stops, sport: activity, alternative: 0)
                try Task.checkCancellation(); drawn = shape; updateGeometry(shape)
            } catch { if Task.isCancelled { return }; self.error = "Jalan belum dapat dihitung. Periksa koneksi atau urungkan titik." }
            drawTask = nil
        }
    }

    private func saveImport(navigate: Bool) {
        guard var shape = imported else { return }
        shape.name = draftName.isEmpty ? shape.name : draftName
        do {
            let route = try SavedCourse(shape: shape)
            try context.transaction { context.insert(route) }
            imported = nil
            if navigate { use(route) } else { display(route) }
        } catch { self.error = error.localizedDescription; sheet = nil }
    }
    private func display(_ route: SavedCourse) {
        do {
            let shape = try route.read()
            selected = route; updateGeometry(shape)
            focus = MapFocus(points: shape.samples.map(\.coordinate)); sheet = nil
        } catch { self.error = error.localizedDescription; sheet = nil }
    }
    private func use(_ route: SavedCourse) {
        do {
            let shape = try route.read()
            var plan = journal.plan
            if plan.sport != shape.sport { plan.workout = nil }
            plan.sport = shape.sport; plan.route = shape; plan.budget = route.budget
            try journal.configure(plan); sheet = nil; nav.tab = .record
        } catch { self.error = error.localizedDescription; sheet = nil }
    }
    private func updateGeometry(_ shape: RouteShape?) {
        visible = shape?.sections ?? []; stats = shape.map { RouteStats($0.samples) }; revision = UUID()
    }
    private func searchPlaces() {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        searchTask?.cancel()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = search
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: 50000, longitudinalMeters: 50000)
        searchTask = Task {
            do {
                let result = try await MKLocalSearch(request: request).start()
                try Task.checkCancellation()
                places = Array(result.mapItems.prefix(5))
                if places.isEmpty { error = "Lokasi tidak ditemukan." }
            } catch { if !Task.isCancelled { self.error = "Pencarian lokasi memerlukan koneksi." } }
        }
    }
    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 44,height: 44).background(Color.panel.opacity(0.95), in: RoundedRectangle(cornerRadius: 14)) }
            .accessibilityLabel(label)
    }
    private func mapButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).padding(.horizontal,12).padding(.vertical,8).background(Color.panel, in: Capsule())
    }
}
