import SwiftData
import SwiftUI

@Model
final class BikePart {
    var kind: String
    var installed: Date
    var initialKm: Double
    var intervalKm: Double
    @Relationship(deleteRule: .cascade, inverse: \BikeService.part) var events: [BikeService] = []

    init(kind: BikePartKind, installed: Date, initialKm: Double, intervalKm: Double) {
        self.kind = kind.rawValue
        self.installed = installed
        self.initialKm = initialKm
        self.intervalKm = intervalKm
    }

    var label: String { BikePartKind(rawValue: kind)?.defaults.label ?? kind }

    func wear(_ rides: [BikeMileage]) -> BikeWear {
        let replacement = events.filter { $0.kind == BikeMaintenance.replacement.rawValue }.map(\.date).max()
        return BikeWear(installed: installed, initialKm: initialKm, intervalKm: intervalKm,
                        lastReplacement: replacement, lastService: events.map(\.date).max(), rides: rides)
    }
}

@Model
final class BikeService {
    var kind: String
    var date: Date
    var part: BikePart?
    var note: String?
    init(_ kind: BikeMaintenance, date: Date = .now) {
        self.kind = kind.rawValue
        self.date = date
    }
}

struct BikeGarageView: View {
    let rides: [BikeMileage]
    @Query(sort: \BikePart.installed, order: .reverse) private var parts: [BikePart]
    @State private var adding = false

    init(rides: [BikeMileage]) { self.rides = rides }

    var body: some View {
        List {
            if parts.isEmpty {
                ContentUnavailableView("Belum ada komponen", systemImage: "wrench.and.screwdriver",
                                       description: Text("Tambahkan komponen untuk menghitung jarak dan jadwal servis dari aktivitas bersepeda."))
            } else {
                let wearByID = Dictionary(uniqueKeysWithValues: parts.map { ($0.persistentModelID, $0.wear(rides)) })
                Section("Komponen • prioritas servis") {
                    ForEach(parts.sorted { (wearByID[$0.persistentModelID]?.fraction ?? 0) >
                            (wearByID[$1.persistentModelID]?.fraction ?? 0) }) { part in
                        NavigationLink {
                            BikePartDetail(part: part, rides: rides)
                        } label: {
                            if let wear = wearByID[part.persistentModelID] {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(part.label).font(.headline)
                                    ProgressView(value: min(1, wear.fraction))
                                    Text("\(wear.status) · \(wear.sinceServiceKm.formatted(.number.precision(.fractionLength(0)))) km sejak servis")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }.padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            Button { adding = true } label: { Label("Tambah komponen", systemImage: "plus.circle") }
        }
        .navigationTitle("Garasi sepeda")
        .sheet(isPresented: $adding) { NavigationStack { BikePartForm() } }
    }
}

private struct BikePartForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var kind: BikePartKind = .chain
    @State private var installed = Calendar.current.startOfDay(for: .now)
    @State private var initialKm: Double? = 0
    @State private var intervalKm: Double? = BikePartKind.chain.defaults.interval
    @State private var failed = false

    var body: some View {
        Form {
            Section("Pemasangan") {
                Picker("Komponen", selection: $kind) {
                    ForEach(BikePartKind.allCases) { kind in Text(kind.defaults.label).tag(kind) }
                }.onChange(of: kind) { _, newKind in intervalKm = newKind.defaults.interval }
                DatePicker("Tanggal pasang", selection: $installed, in: ...Date.now, displayedComponents: .date)
            }
            Section {
                LabeledContent("Jarak awal (km)") { number("0", value: $initialKm) }
                LabeledContent("Interval servis (km)") { number("3000", value: $intervalKm) }
            } footer: {
                Text("Jarak awal untuk komponen bekas. Setelah dipasang, hanya aktivitas bersepeda yang menambah jarak.")
            }
        }
        .navigationTitle("Tambah komponen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Simpan") { save() }.disabled(!(intervalKm.map { $0.isFinite && $0 > 0 } ?? false) ||
                                                       !(initialKm.map { $0.isFinite && $0 >= 0 } ?? false))
            }
        }
        .alert("Komponen gagal disimpan", isPresented: $failed) { Button("Tutup") {} }
    }

    private func number(_ prompt: String, value: Binding<Double?>) -> some View {
        TextField(prompt, value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
    }

    private func save() {
        guard let initialKm, let intervalKm, initialKm.isFinite, initialKm >= 0,
              intervalKm.isFinite, intervalKm > 0 else { return }
        let part = BikePart(kind: kind, installed: Calendar.current.startOfDay(for: installed),
                            initialKm: initialKm, intervalKm: intervalKm)
        context.insert(part)
        do { try context.save(); dismiss() }
        catch { context.delete(part); failed = true }
    }
}

private struct BikePartDetail: View {
    @Environment(\.modelContext) private var context
    let part: BikePart
    let rides: [BikeMileage]
    @State private var action: BikeMaintenance?
    @State private var failed = false

    var body: some View {
        let wear = part.wear(rides)
        List {
            Section("Status") {
                Text(wear.status).font(.headline)
                LabeledContent("Total komponen", value: distance(wear.lifetimeKm))
                LabeledContent(wear.remainingKm >= 0 ? "Menuju servis" : "Melewati interval",
                               value: distance(abs(wear.remainingKm)))
                LabeledContent("Interval servis", value: distance(wear.intervalKm))
                LabeledContent("Terpasang", value: part.installed.formatted(date: .abbreviated, time: .omitted))
            }
            Section("Perawatan") {
                Button("Tandai servis") { action = .service }
                Button("Ganti baru") { action = .replacement }
            }
            Section("Riwayat perawatan") {
                if part.events.isEmpty { Text("Belum ada perawatan tercatat.").foregroundStyle(.secondary) }
                ForEach(part.events.sorted { $0.date > $1.date }) { event in
                    LabeledContent(BikeMaintenance(rawValue: event.kind)?.label ?? event.kind,
                                   value: event.date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
        .navigationTitle(part.label)
        .confirmationDialog("Catat perawatan hari ini?", isPresented: Binding(get: { action != nil },
                             set: { if !$0 { action = nil } }), presenting: action) { kind in
            Button(kind.label) { log(kind) }
            Button("Batal", role: .cancel) {}
        } message: { kind in
            Text(kind == .service ? "Jarak sejak servis akan dihitung dari nol." :
                                  "Total jarak komponen pengganti dan jarak sejak servis dimulai dari nol.")
        }
        .alert("Perawatan gagal disimpan", isPresented: $failed) { Button("Tutup") {} }
    }

    private func distance(_ km: Double) -> String { "\(km.formatted(.number.precision(.fractionLength(0...1)))) km" }
    private func log(_ kind: BikeMaintenance) {
        let event = BikeService(kind)
        context.insert(event)
        event.part = part
        do { try context.save() }
        catch { context.delete(event); failed = true }
    }
}
