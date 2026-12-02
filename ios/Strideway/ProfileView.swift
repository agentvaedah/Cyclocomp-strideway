import SwiftData
import SwiftUI

struct ProfileView: View {
    let journal: RideJournal
    @Environment(AppNav.self) private var nav
    @AppStorage("athlete.name") private var name = ""
    @AppStorage("athlete.bike") private var bike = ""
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse) private var rides: [Ride]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(name.isEmpty ? "Atlet Strideway" : name, systemImage: "person.crop.circle").font(.title2.bold())
                    if !bike.isEmpty { LabeledContent("Sepeda", value: bike) }
                }
                Section("Progres sepanjang waktu") {
                    LabeledContent("Aktivitas", value: "\(rides.count)")
                    LabeledContent("Jarak total", value: RideFormat.km(rides.reduce(0) { $0 + $1.meters }))
                    LabeledContent("Durasi aktif", value: RideFormat.duration(rides.reduce(0) { $0 + $1.elapsed }))
                    if let longest = rides.max(by: { $0.meters < $1.meters }) {
                        NavigationLink { RideDetail(ride: longest, journal: journal) } label: {
                            LabeledContent("Terjauh", value: RideFormat.km(longest.meters))
                        }
                    }
                }
                Section {
                    NavigationLink { HistoryView(journal: journal) } label: { Label("Riwayat aktivitas", systemImage: "clock.arrow.circlepath") }
                    NavigationLink {
                        BikeGarageView(rides: rides.filter { $0.sport == .ride }.map { BikeMileage(start: $0.started, meters: $0.meters) })
                    } label: { Label("Garasi sepeda", systemImage: "wrench.and.screwdriver") }
                    Button { nav.coach = true } label: { Label("AI Coach", systemImage: "message") }
                    NavigationLink { AthleteSettings(journal: journal) } label: { Label("Pengaturan", systemImage: "gearshape") }
                }
            }
            .navigationTitle("Profil")
        }
    }
}

private struct AthleteSettings: View {
    let journal: RideJournal
    @AppStorage("athlete.name") private var name = ""
    @AppStorage("athlete.bike") private var bike = ""
    @AppStorage("athlete.weeklyKM") private var goal = 75
    @AppStorage("athlete.defaultSport") private var sport = Sport.ride.rawValue
    @AppStorage("record.autoLock") private var lock = false
    @AppStorage("appearance.theme") private var theme = AppTheme.system
    @State private var keySettings = false
    var body: some View {
        Form {
            Section("Profil atlet") {
                TextField("Nama atlet", text: $name)
                TextField("Jenis sepeda", text: $bike)
                Stepper("Target mingguan · \(goal) km", value: $goal, in: 5...1500, step: 5)
                Picker("Olahraga awal", selection: $sport) {
                    ForEach(Sport.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .onChange(of: sport) { _, raw in
                    if journal.ride == nil, journal.plan.route == nil, journal.plan.workout == nil {
                        try? journal.configure(.init(sport: Sport(rawValue: raw) ?? .ride))
                    }
                }
            }
            Section("Tampilan") {
                Picker("Tema", selection: $theme) {
                    ForEach(AppTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section("Rekam") { Toggle("Kunci sentuhan saat mulai", isOn: $lock) }
            Section("AI Coach") { Button("Kunci dan model OpenRouter") { keySettings = true } }
        }
        .navigationTitle("Pengaturan")
        .sheet(isPresented: $keySettings) { CoachSettings() }
    }
}
