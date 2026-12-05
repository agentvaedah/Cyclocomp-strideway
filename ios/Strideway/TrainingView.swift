import SwiftData
import SwiftUI

struct TrainingView: View {
    let journal: RideJournal
    @Query(sort: \TrainingPlan.created, order: .reverse) private var plans: [TrainingPlan]
    @Query(filter: #Predicate<Ride> { $0.finished != nil && $0.workoutID != nil }) private var logged: [Ride]
    @Environment(AppNav.self) private var nav
    @State private var create = false
    @State private var selected: Workout?
    @State private var libraryTab = false
    @State private var sport: Sport = .ride
    @State private var level = 0
    @State private var showPast = false

    var body: some View {
        NavigationStack {
            List {
                Text("Latihan").font(BrandFont.title).listRowBackground(Color.ink)
                Picker("Bagian latihan", selection: $libraryTab) {
                    Text("Rencana").tag(false); Text("Sesi").tag(true)
                }.pickerStyle(.segmented)
                if !libraryTab {
                Section("Rencana saya") {
                    if let plan = plans.first {
                        Text(plan.goal).font(.headline)
                        LabeledContent("Target") { Text(plan.deadline, format: .dateTime.day().month(.wide).year()) }
                        Toggle("Tampilkan sesi sebelumnya", isOn: $showPast)
                        if let sessions = try? plan.sessions() {
                            let today = Calendar.current.startOfDay(for: .now)
                            let visible = sessions.filter { showPast || $0.date >= today }
                            if visible.isEmpty { Text("Semua jadwal sudah berlalu.").foregroundStyle(.secondary) }
                            ForEach(visible) { scheduled in
                                Button { selected = scheduled.workout } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(scheduled.date, format: .dateTime.weekday(.abbreviated).day().month(.wide))
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text(scheduled.workout.title).foregroundStyle(.primary)
                                        if let ride = logged.first(where: { $0.workoutID == scheduled.id }) {
                                            Text("Terekam · \(RideFormat.duration(ride.elapsed)) / \(scheduled.workout.minutes) menit")
                                                .font(.footnote)
                                        } else { Text("\(scheduled.workout.minutes) menit").font(.footnote) }
                                    }
                                }
                            }
                        } else { Text("Jadwal gagal dibaca.") }
                    }
                    Button(plans.isEmpty ? "Buat rencana latihan" : "Ganti rencana latihan") { create = true }
                }
                } else {
                Section("Pustaka sesi") {
                    Picker("Olahraga", selection: $sport) { ForEach(Sport.allCases) { Text($0.title).tag($0) } }
                    Picker("Level", selection: $level) {
                        Text("Pemula").tag(0); Text("Menengah").tag(1); Text("Lanjut").tag(2); Text("Elite").tag(3)
                    }
                    let library = sport == .ride ? CyclingWorkouts.library(level: level) :
                        (0..<4).map { Workout.build(kind: $0, sport: .run, level: level) }
                    ForEach(library, id: \.title) { workout in
                        Button { selected = workout } label: {
                            LabeledContent(workout.title, value: "\(workout.minutes) menit")
                        }
                    }
                }
                }
                NavigationLink("Tes FTP dan zona") { ZoneSettings() }
                Button { nav.coach = true } label: { Label("Tanya AI Coach", systemImage: "message") }
            }
            .scrollContentBackground(.hidden).background(Color.ink).navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $create) { PlanEditor(oldPlans: plans) }
            .sheet(item: $selected) { WorkoutDetail(workout: $0, journal: journal) }
        }
    }
}

private struct PlanEditor: View {
    let oldPlans: [TrainingPlan]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sport: Sport = .ride
    @State private var level = 0
    @State private var focus = 0
    @State private var date = Calendar.current.date(byAdding: .weekOfYear, value: 4, to: .now)!
    @State private var days: Set<Int> = [3, 5, 7]
    @State private var error: String?
    @AppStorage("coach.model") private var model = "openrouter/free"
    @State private var consent: CoachRequest?
    @State private var keys = false
    @State private var generating: Task<Void,Never>?
    @State private var proposed: [ScheduledWorkout]?
    private let names = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Tujuan") {
                    TextField("Nama target", text: $name)
                    Picker("Olahraga", selection: $sport) { ForEach(Sport.allCases) { Text($0.title).tag($0) } }
                    Picker("Fokus", selection: $focus) { Text("Daya tahan").tag(0); Text("Kecepatan").tag(1) }
                    DatePicker("Tanggal target", selection: $date, in: Date.now..., displayedComponents: .date)
                    Picker("Level", selection: $level) {
                        Text("Pemula").tag(0); Text("Menengah").tag(1); Text("Lanjut").tag(2); Text("Elite").tag(3)
                    }
                }
                Section("Hari latihan") {
                    ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                        Toggle(names[day - 1], isOn: Binding(get: { days.contains(day) }, set: { on in
                            if on { days.insert(day) } else { days.remove(day) }
                        }))
                    }
                }
                Section("Rencana AI opsional") {
                    Button("Tinjau permintaan AI") { previewAI() }.disabled(generating != nil || days.isEmpty || name.isEmpty)
                    if generating != nil { ProgressView("Menunggu OpenRouter…") }
                    if let proposed {
                        Text("Usulan untuk " + String(proposed.count) + " sesi").font(BrandFont.heading)
                        ForEach(proposed.prefix(6)) { day in Text(day.date.formatted(.dateTime.day().month()) + " · " + day.workout.title) }
                        Button("Simpan usulan AI") { persist(proposed) }
                    }
                }
                if !oldPlans.isEmpty { Text("Menyimpan akan mengganti jadwal saat ini. Aktivitas yang sudah direkam tetap tersimpan.").font(.footnote) }
                if let error { Text(error) }
            }
            .navigationTitle("Rencana latihan")
            .onChange(of: inputs) { proposed = nil; generating?.cancel() }
            .onDisappear { generating?.cancel() }
            .sheet(isPresented: $keys) { CoachSettings() }
            .sheet(item: $consent) { payload in
                ProviderConsent(payload: payload, additional: nil) { consent = nil; generateAI(payload) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }.disabled(days.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
    private var inputs: String {
        [name,sport.rawValue,String(level),String(focus),String(date.timeIntervalSince1970),days.sorted().map(String.init).joined(separator:",")].joined(separator:" · ")
    }
    private func schedule() throws -> [ScheduledWorkout] {
        try TrainingPlan.generate(from: .now, until: date, weekdays: days, level: level, sport: sport, focus: focus)
    }
    private func previewAI() {
        do {
            guard try KeychainCredential.coach.read() != nil else { keys = true; return }
            _ = try schedule()
            consent = CoachRequest(model: model, content: """
            Rancang siklus periodisasi \(sport.title) untuk target \(name.prefix(160)), tanggal \(date.formatted(date:.numeric,time:.omitted)), level \(level), \(days.count) kali per minggu, fokus \(focus == 0 ? "daya tahan" : "kecepatan"). Kembalikan hanya JSON {"cycle":[2,0,3,0]} dengan 2–12 nomor sesi berurutan: 0 pemulihan, 1 interval, 2 daya tahan, 3 tempo. Aplikasi mengulang siklus pada hari pilihan dan meringankan pekan pemulihan serta menjelang lomba.
            """)
        } catch { self.error = error.localizedDescription }
    }
    private func generateAI(_ payload: CoachRequest) {
        struct PlanReply: Decodable { let cycle: [Int] }
        proposed = nil; error = nil
        generating = Task {
            defer { generating = nil }
            do {
                guard let key = try KeychainCredential.coach.read() else { throw StrideError("Kunci belum tersedia.") }
                let text = try await CoachService().send(payload,key:key)
                let cycle = try CoachRequest.decode(PlanReply.self,from:text).cycle
                guard (2...12).contains(cycle.count), cycle.allSatisfy({ (0...3).contains($0) }) else { throw StrideError("Siklus usulan tidak valid.") }
                try Task.checkCancellation()
                let calendar = Calendar.current
                let first = calendar.startOfDay(for: .now), last = calendar.startOfDay(for: date)
                let days = calendar.dateComponents([.day],from:first,to:last).day ?? 0
                proposed = try schedule().enumerated().map { i,day in
                    let week = max(0,calendar.dateComponents([.day],from:first,to:day.date).day ?? 0)/7
                    let left = calendar.dateComponents([.day],from:day.date,to:last).day ?? 0
                    let kind = week % 4 == 3 || (days >= 14 && left < 5) ? 0 : cycle[i % cycle.count]
                    return ScheduledWorkout(date:day.date,workout:Workout.build(kind:kind,sport:sport,level:level,progression:week%4))
                }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    private func save() {
        do { persist(try schedule()) } catch { self.error = error.localizedDescription }
    }
    private func persist(_ sessions: [ScheduledWorkout]) {
        do {
            let plan = try TrainingPlan(goal: String(name.prefix(160)), deadline: date, sessions: sessions)
            try context.transaction {
                for old in oldPlans { context.delete(old) }
                context.insert(plan)
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct WorkoutDetail: View {
    let workout: Workout
    @AppStorage("athlete.ftp") private var ftp = 200
    let journal: RideJournal
    @Environment(AppNav.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(workout.sport.title, systemImage: workout.sport.icon)
                    LabeledContent("Durasi", value: "\(workout.minutes) menit")
                }
                Section("Interval dan target") {
                    ForEach(workout.steps) { step in
                        LabeledContent(step.label, value: RideFormat.duration(Double(step.seconds)) + " · " + step.target(ftp: ftp))
                    }
                }
                Button { select() } label: { Label("Pakai latihan di Rekam", systemImage: "play.fill") }
                if let error { Text(error) }
            }
            .navigationTitle(workout.title)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Tutup") { dismiss() } } }
        }
    }
    private func select() {
        do {
            var plan = journal.plan
            if plan.sport != workout.sport { plan.route = nil; plan.budget = nil }
            plan.sport = workout.sport
            plan.workout = workout
            try journal.configure(plan)
            dismiss()
            nav.tab = .record
        } catch { self.error = error.localizedDescription }
    }
}
