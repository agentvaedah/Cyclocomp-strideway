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
    var body: some View {
        List { ActivityHistorySections(rides: rides, journal: journal) }.navigationTitle("Riwayat")
    }
}

struct ActivityHistorySections: View {
    let rides: [Ride]
    let journal: RideJournal
    @State private var search = ""
    @State private var sport: Sport?
    @State private var recent = false
    private var grouped: [Date: [Ride]] {
        let c = ActivityInsights.calendar
        let cutoff = c.date(byAdding: .day, value: -30, to: .now) ?? .distantPast
        let filtered = rides.filter {
            (sport == nil || $0.sport == sport) && (!recent || $0.started >= cutoff) &&
            (search.isEmpty || ($0.displayName + " " + $0.sport.title).localizedCaseInsensitiveContains(search))
        }
        return Dictionary(grouping: filtered, by: { c.dateInterval(of: .month, for: $0.started)!.start })
    }
    var body: some View {
        Section {
            TextField("Cari aktivitas", text: $search)
            Picker("Olahraga", selection: $sport) {
                Text("Semua").tag(nil as Sport?)
                ForEach(Sport.allCases) { Text($0.title).tag(Optional($0)) }
            }
            Toggle("30 hari terakhir", isOn: $recent)
        }
        let groups = grouped
        if groups.isEmpty { Text(rides.isEmpty ? "Belum ada aktivitas tersimpan." : "Tidak ada aktivitas yang cocok.") }
        ForEach(groups.keys.sorted(by: >), id: \.self) { month in
            Section {
                ForEach(groups[month] ?? []) { ride in
                    NavigationLink { RideDetail(ride: ride, journal: journal) } label: { RideRow(ride: ride) }
                }
            } header: { Text(month, format: .dateTime.month(.wide).year()) }
        }
    }
}

private struct ActivityDocument: FileDocument {
    static let type = UTType(filenameExtension: "gpx") ?? UTType(importedAs: "id.web.strideway.gpx")
    static let tcx = UTType(filenameExtension: "tcx") ?? UTType(importedAs: "id.web.strideway.tcx")
    static var readableContentTypes: [UTType] { [type,tcx] }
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
    @AppStorage("privacy.zone") private var zone = Data()
    @State private var deleting = false
    @State private var document: ActivityDocument?
    @State private var exporting = false
    @State private var exportType = ActivityDocument.type

    var body: some View {
        List {
            Section {
                Label(ride.displayName, systemImage: ride.sport.icon).font(.title2.bold())
                Text(ride.started, format: .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
                RideMetrics(meters: ride.meters, elapsed: ride.elapsed, moving: ride.moving)
                LabeledContent("Kecepatan rata-rata", value: RideFormat.number(ride.averageSpeedKMH) + " km/jam")
                LabeledContent("Laju maks.", value: ride.maxSpeed.map { RideFormat.number($0 * 3.6) + " km/jam" } ?? "Belum diketahui")
                LabeledContent("Total naik", value: RideFormat.ascent(ride.ascentMeters))
                if let hr = ride.averageHR { LabeledContent("HR rata-rata", value: RideFormat.number(hr,digits: 0) + " bpm") }
            }
            Section("Lintasan") {
                TrackMap(segments: segments, follow: false, emptyMessage: "Tanpa titik GPS").frame(height: 250)
                if let stats { ElevationChart(stats: stats) }
            }
            Section {
                Button("Ganti judul") { title = ride.displayName; rename = true }
                Button("Simpan sebagai rute") { saveRoute() }.disabled(samples.count < 2)
                Button("Ekspor GPX") {
                    exportType = ActivityDocument.type
                    document = ActivityDocument(TrackDocuments.gpx(name: ride.displayName, samples: samples, sport: ride.sport))
                    exporting = true
                }.disabled(samples.isEmpty)
                Button("Ekspor TCX") {
                    do {
                        document = try ActivityDocument(TrackDocuments.tcx(ride: ride, samples: samples))
                        exportType = ActivityDocument.tcx
                        exporting = true
                    } catch { message = error.localizedDescription }
                }.disabled(samples.isEmpty)
                Button("Hapus aktivitas", role: .destructive) { deleting = true }
                if let message { Text(message) }
            }
        }
        .navigationTitle("Detail aktivitas").navigationBarTitleDisplayMode(.inline)
        .task(id: zone) {
            do {
                samples = try journal.visibleSamples(for: ride, zone: zone)
                stats = RouteStats(samples)
                segments = RouteShape(name: "", sport: ride.sport, samples: samples, stops: [], source: "").sections
            } catch { message = "Lintasan gagal dibaca." }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: exportType,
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
