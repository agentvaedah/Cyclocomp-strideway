import SwiftData
import SwiftUI

struct ProfileView: View {
    let journal: RideJournal
    @Environment(AppNav.self) private var nav
    @AppStorage("athlete.name") private var name = ""
    @AppStorage("athlete.bike") private var bike = ""
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse) private var rides: [Ride]

    @State private var activities = false
    @AppStorage("challenge.awards") private var awards = ""

    var body: some View {
        NavigationStack {
            List {
                HStack {
                    Text("You").font(BrandFont.title)
                    Spacer()
                    NavigationLink { AthleteSettings(journal: journal) } label: {
                        Image(systemName: "gearshape").accessibilityLabel("Pengaturan")
                    }.buttonStyle(.plain)
                }.listRowBackground(Color.ink)
                Section {
                    Label(name.isEmpty ? "Atlet Strideway" : name, systemImage: "person.crop.circle").font(.title2.bold())
                    if !bike.isEmpty { LabeledContent("Sepeda", value: bike) }
                }
                Picker("Halaman", selection: $activities) {
                    Text("Progress").tag(false); Text("Aktivitas").tag(true)
                }.pickerStyle(.segmented)
                if activities {
                    ActivityHistorySections(rides: rides, journal: journal)
                } else {
                Section { ProgressCard(rides: rides) }
                Section("Progress") {
                    let streak = ActivityInsights.streak(rides, weekly: true)
                    LabeledContent("Minggu beruntun", value: String(streak.current))
                    LabeledContent("Streak terpanjang", value: String(streak.longest))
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
                Section("Rekor pribadi") {
                    ForEach(Sport.allCases) { sport in
                        if let best = rides.filter({ $0.sport == sport && $0.averageSpeedKMH > 0 }).max(by: { $0.averageSpeedKMH < $1.averageSpeedKMH }) {
                            NavigationLink { RideDetail(ride: best, journal: journal) } label: {
                                LabeledContent(sport.title + " tercepat", value: RideFormat.number(best.averageSpeedKMH) + " km/j")
                            }
                        }
                    }
                }
                if !awards.isEmpty {
                    Section("Penghargaan") { ForEach(awards.split(separator: "|").map(String.init), id: \.self) { Text($0.replacingOccurrences(of: "@", with: " · ")) } }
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
            .scrollContentBackground(.hidden).background(Color.ink).navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct AthleteSettings: View {
    let journal: RideJournal
    @AppStorage("athlete.name") private var name = ""
    @AppStorage("athlete.bike") private var bike = ""
    @AppStorage("athlete.weeklyKM") private var goal = 75
    @AppStorage("athlete.defaultSport") private var sport = Sport.ride.rawValue
    @AppStorage("record.autoReroute") private var autoReroute = false
    @AppStorage("record.voice") private var voice = false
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
            NavigationLink("Peta") { MapSettings() }
            NavigationLink("Privacy Zone") { PrivacySettings() }
            NavigationLink("Perangkat Bluetooth") { DeviceSettings() }
            NavigationLink("Tes FTP dan zona HR/daya") { ZoneSettings() }
            Section("Rekam") {
                Toggle("Kunci sentuhan saat mulai", isOn: $lock)
                Toggle("Suara belokan dan interval", isOn: $voice)
                Toggle("Hitung ulang rute otomatis", isOn: $autoReroute)
                Text("Saat aktif, setelah peringatan keluar jalur selama 10 detik, Strideway mengirim posisi dan tujuan ke BRouter untuk mencari jalan kembali ke tujuan.").font(.footnote)
            }
            Section("AI Coach") { Button("Kunci dan model OpenRouter") { keySettings = true } }
        }
        .navigationTitle("Pengaturan")
        .sheet(isPresented: $keySettings) { CoachSettings() }
    }
}
