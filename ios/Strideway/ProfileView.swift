import SwiftData
import SwiftUI

struct ProfileView: View {
    let journal: RideJournal
    @Environment(AppNav.self) private var nav
    @AppStorage("athlete.name") private var name = ""
    @AppStorage("athlete.bike") private var bike = ""
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse) private var rides: [Ride]

    @AppStorage("athlete.bio") private var bio = ""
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
                    if !bio.isEmpty { Text(bio).font(.subheadline) }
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
    @AppStorage("athlete.weeklyKM") private var goal = 75
    @AppStorage("athlete.defaultSport") private var sport = Sport.ride.rawValue
    @AppStorage("record.autoReroute") private var autoReroute = false
    @AppStorage("record.voice") private var voice = false
    @AppStorage("record.autoLock") private var lock = false
    @AppStorage("appearance.theme") private var theme = AppTheme.system
    @State private var keySettings = false
    var body: some View {
        Form {
            NavigationLink("Parameter atlet") { AthleteParameters() }
            Section("Target") {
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
            NavigationLink("Backup & restore") { BackupSettings(journal: journal) }
            Section("AI Coach") { Button("Kunci dan model OpenRouter") { keySettings = true } }
        }
        .navigationTitle("Pengaturan")
        .sheet(isPresented: $keySettings) { CoachSettings() }
    }
}

/// The Android athlete profile: the same fields, defaults and limits, saved together.
struct AthleteParameters: View {
    @AppStorage("athlete.name") private var savedName = ""
    @State private var name = ""
    @AppStorage("athlete.bio") private var savedBio = ""
    @State private var bio = ""
    @AppStorage("athlete.bikeType") private var savedBiketype = "ROAD"
    @State private var bikeType = "ROAD"
    @AppStorage("athlete.bike") private var savedBike = ""
    @State private var bike = ""
    @AppStorage("athlete.female") private var savedFemale = false
    @State private var female = false
    @AppStorage("athlete.height") private var height = 170.0
    @AppStorage("athlete.weight") private var weight = 70.0
    @AppStorage("athlete.age") private var age = 30
    @AppStorage("athlete.ftp") private var ftp = 200
    @AppStorage("athlete.maxHR") private var maxHR = 190
    @AppStorage("athlete.restHR") private var restHR = 60
    @AppStorage("athlete.bikeWeight") private var bikeWeight = 9.0
    @State private var text: [String: String] = [:]
    @State private var saved = false
    static let bikes = [("ROAD","Road bike"),("GRAVEL","Gravel"),("MTB","MTB"),("FOLDING","Sepeda lipat"),("CITY","City / hybrid"),
                        ("EBIKE","E-bike"),("TT","Time trial"),("NONE","Tidak bersepeda")]
    // FTP and heart-rate limits are the ones Tes FTP dan zona accepts, so a value saved there never blocks this form.
    static let limits: [(key: String, label: String, range: ClosedRange<Double>, decimal: Bool)] = [
        ("height","Tinggi (cm)",100...230,true), ("weight","Berat (kg)",30...200,true), ("age","Usia",10...90,false),
        ("ftp","FTP (W)",1...2000,false), ("maxHR","HR max",100...250,false), ("restHR","HR istirahat",25...130,false),
        ("bikeWeight","Berat sepeda (kg)",3...40,true)]

    static func parse(_ raw: String, _ limit: (key: String, label: String, range: ClosedRange<Double>, decimal: Bool)) -> Double? {
        let cleaned = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = limit.decimal ? Double(cleaned) : Int(cleaned).map(Double.init), limit.range.contains(value) else { return nil }
        return value
    }
    private var values: [String: Double]? {
        var result: [String: Double] = [:]
        for limit in Self.limits {
            guard let value = Self.parse(text[limit.key] ?? "", limit) else { return nil }
            result[limit.key] = value
        }
        guard result["restHR"]! < result["maxHR"]! else { return nil }
        return result
    }

    var body: some View {
        Form {
            Section("Profil") {
                TextField("Nama", text: $name)
                TextField("Bio", text: $bio, axis: .vertical).lineLimit(1...4)
                    .onChange(of: bio) { _, value in if value.count > 160 { bio = String(value.prefix(160)) } }
                Picker("Jenis sepeda", selection: $bikeType) { ForEach(Self.bikes, id: \.0) { Text($0.1).tag($0.0) } }
                if bikeType != "NONE" { TextField("Nama sepeda (opsional)", text: $bike) }
            }
            Section {
                Picker("Jenis kelamin", selection: $female) { Text("Pria").tag(false); Text("Wanita").tag(true) }.pickerStyle(.segmented)
                ForEach(Self.limits, id: \.key) { limit in
                    let valid = Self.parse(text[limit.key] ?? "", limit) != nil
                    LabeledContent(limit.label) {
                        TextField(limit.label, text: Binding(get: { text[limit.key] ?? "" }, set: { text[limit.key] = $0; saved = false }))
                            .keyboardType(limit.decimal ? .decimalPad : .numberPad).multilineTextAlignment(.trailing)
                            .foregroundStyle(valid ? Color.brandText : .red)
                    }
                    if !valid {
                        Text("Isi \(RideFormat.number(limit.range.lowerBound, digits: 0))–\(RideFormat.number(limit.range.upperBound, digits: 0))")
                            .font(.caption).foregroundStyle(.red)
                    }
                }
            }
            Section {
                Button("Simpan profil") {
                    guard let v = values else { return }
                    height = v["height"]!; weight = v["weight"]!; age = Int(v["age"]!); ftp = Int(v["ftp"]!)
                    maxHR = Int(v["maxHR"]!); restHR = Int(v["restHR"]!); bikeWeight = v["bikeWeight"]!
                    savedName = name; savedBio = bio; savedBiketype = bikeType; savedBike = bike; savedFemale = female
                    saved = true
                }.disabled(values == nil)
                if saved { Text("Tersimpan").foregroundStyle(.green) }
                else if values == nil { Text("Periksa isian yang merah. HR istirahat harus di bawah HR max.").font(.caption).foregroundStyle(.red) }
            } footer: {
                Text("FTP dan detak jantung dipakai untuk zona, target interval dan beban latihan. Semua parameter ikut dalam backup yang kompatibel dengan Android.")
            }
        }
        .navigationTitle("Parameter atlet")
        .onChange(of: [name, bio, bikeType, bike, String(female)]) { _, _ in saved = false }
        .onAppear {
            name = savedName; bio = savedBio; bikeType = savedBiketype; bike = savedBike; female = savedFemale
            func plain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v).replacingOccurrences(of: ".", with: ",") }
            text = ["height": plain(height), "weight": plain(weight), "age": String(age), "ftp": String(ftp),
                    "maxHR": String(maxHR), "restHR": String(restHR), "bikeWeight": plain(bikeWeight)]
        }
    }
}
