import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct RideRow: View {
    let ride: Ride
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(ride.displayName, systemImage: ride.sport.icon).font(.headline)
            Text(ride.started, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                .foregroundStyle(.secondary).font(.caption)
            Text("\(RideFormat.km(ride.meters)) · \(RideFormat.duration(ride.elapsed))").font(.subheadline.monospacedDigit())
        }.padding(.vertical, 3)
    }
}

struct HistoryView: View {
    let journal: RideJournal
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse)
    private var rides: [Ride]
    @State private var search = ""
    @State private var sport: Sport?
    @State private var recent = false

    var body: some View {
        List {
            Section {
                Picker("Olahraga", selection: $sport) {
                    Text("Semua").tag(nil as Sport?)
                    ForEach(Sport.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Toggle("30 hari terakhir", isOn: $recent)
            }
            Section("Aktivitas") {
                let filtered = rides.filter { ride in
                    let month = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .distantPast
                    return (sport == nil || ride.sport == sport) && (!recent || ride.started >= month) &&
                        (search.isEmpty || (ride.displayName + " " + ride.sport.title).localizedCaseInsensitiveContains(search))
                }
                if filtered.isEmpty { Text(rides.isEmpty ? "Belum ada aktivitas tersimpan." : "Tidak ada aktivitas yang cocok.") }
                ForEach(filtered) { ride in
                    NavigationLink { RideDetail(ride: ride, journal: journal) } label: { RideRow(ride: ride) }
                }
            }
        }
        .navigationTitle("Riwayat").searchable(text: $search, prompt: "Cari aktivitas")
    }
}

private struct GPXDocument: FileDocument {
    static let type = UTType(filenameExtension: "gpx") ?? UTType(importedAs: "id.web.strideway.gpx")
    static var readableContentTypes: [UTType] { [type] }
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct RideDetail: View {
    let ride: Ride
    let journal: RideJournal
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var segments: [TrackSegment] = []
    @State private var samples: [GeoSample] = []
    @State private var stats: RouteStats?
    @State private var message: String?
    @State private var rename = false
    @State private var title = ""
    @State private var deleting = false
    @State private var document: GPXDocument?
    @State private var exporting = false

    var body: some View {
        List {
            Section {
                Label(ride.displayName, systemImage: ride.sport.icon).font(.title2.bold())
                Text(ride.started, format: .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
                RideMetrics(meters: ride.meters, elapsed: ride.elapsed, moving: ride.moving)
                LabeledContent("Laju rata-rata aktif", value: ride.elapsed > 0 ? RideFormat.number(ride.meters / ride.elapsed * 3.6) + " km/jam" : "—")
                LabeledContent("Laju maks.", value: ride.maxSpeed.map { RideFormat.number($0 * 3.6) + " km/jam" } ?? "Belum diketahui")
                LabeledContent("Total naik", value: RideFormat.ascent(ride.ascentMeters))
            }
            Section("Lintasan") {
                TrackMap(segments: segments, follow: false, emptyMessage: "Tanpa titik GPS").frame(height: 250)
                if let stats { ElevationChart(stats: stats) }
            }
            Section {
                Button("Ganti judul") { title = ride.displayName; rename = true }
                Button("Simpan sebagai rute") { saveRoute() }.disabled(samples.count < 2)
                Button("Ekspor GPX") {
                    document = GPXDocument(TrackDocuments.gpx(name: ride.displayName, samples: samples, sport: ride.sport))
                    exporting = true
                }.disabled(samples.isEmpty)
                Button("Hapus aktivitas", role: .destructive) { deleting = true }
                if let message { Text(message) }
            }
        }
        .navigationTitle("Detail aktivitas").navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                samples = try journal.samples(for: ride)
                stats = RouteStats(samples)
                segments = RouteShape(name: "", sport: ride.sport, samples: samples, stops: [], source: "").sections
            } catch { message = "Lintasan gagal dibaca." }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: GPXDocument.type,
                      defaultFilename: "Strideway-" + String(ride.id.uuidString.prefix(8))) { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .alert("Ganti judul", isPresented: $rename) {
            TextField("Judul aktivitas", text: $title)
            Button("Simpan") {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                do { try context.transaction { ride.title = String(trimmed.prefix(160)) } }
                catch { message = "Judul gagal disimpan." }
            }
            Button("Batal", role: .cancel) {}
        }
        .confirmationDialog("Hapus aktivitas dan lintasannya?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Hapus aktivitas", role: .destructive) {
                let id = ride.id
                do {
                    try context.transaction {
                        try context.delete(model: TrackPoint.self, where: #Predicate { $0.rideID == id })
                        context.delete(ride)
                    }
                    dismiss()
                } catch { message = "Aktivitas gagal dihapus." }
            }
        }
    }
    private func saveRoute() {
        do {
            let route = try SavedCourse(shape: .init(name: ride.displayName, sport: ride.sport, samples: samples,
                                                     stops: [], source: "Rekaman"))
            try context.transaction { context.insert(route) }
            message = "Lintasan tersimpan di Peta."
        } catch { message = "Lintasan gagal disimpan." }
    }
}
