import Charts
import SwiftData
import SwiftUI

enum AppTab { case home, routes, record, training, profile }

@Observable final class AppNav {
    var tab: AppTab = .home
    var coach = false
    var locked = false
}

struct HomeView: View {
    let journal: RideJournal
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse)
    private var rides: [Ride]
    @Query(sort: \SavedCourse.name) private var courses: [SavedCourse]
    @Environment(AppNav.self) private var nav
    @AppStorage("home.eventID") private var eventID = ""
    @AppStorage("athlete.name") private var athlete = ""
    @State private var budgetSheet: SavedCourse?
    @State private var error: String?

    private var event: SavedCourse? { courses.first { $0.id.uuidString == eventID } }
    private var week: [Ride] {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return rides.filter { interval.contains($0.started) }
    }
    @Query(sort: \TrainingPlan.created, order: .reverse) private var plans: [TrainingPlan]
    @State private var selectingEvent = false
    @State private var eventStats: RouteStats?
    @AppStorage("athlete.restHR") private var restHR = 60
    @AppStorage("athlete.maxHR") private var maxHR = 190
    @AppStorage("athlete.female") private var female = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Today").font(BrandFont.title)
                            Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                                .font(BrandFont.body).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Button { nav.tab = .profile } label: {
                            Text(String((athlete.isEmpty ? "Strideway" : athlete).prefix(1)).uppercased())
                                .font(BrandFont.heading).frame(width: 44, height: 44)
                                .background(Color.signal.opacity(0.15), in: Circle())
                        }.accessibilityLabel("Buka profil")
                    }
                    let weeklyKM = week.reduce(0) { $0 + $1.meters } / 1000
                    VStack(alignment: .leading) {
                        HStack {
                            BrandMetric(label: "MINGGU INI", value: RideFormat.number(weeklyKM, digits: 0), unit: "km")
                            let gain = week.compactMap(\.ascentMeters)
                            BrandMetric(label: "NAIK", value: gain.count == week.count ? RideFormat.number(gain.reduce(0,+), digits: 0) : "—", unit: "m")
                            BrandMetric(label: "AKTIVITAS", value: String(week.count))
                        }
                    }.strideCard()
                    eventCard
                    trainingCard
                    InsightCarousel(rides: rides)
                    MonthlyChallenges(rides: rides)
                    Text("Aktivitas").font(BrandFont.heading)
                    if rides.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Belum ada aktivitas").font(BrandFont.heading)
                            Text("Rekam ride atau run pertamamu, atau impor file .gpx, .tcx, .fit dari event Audax lewat tab Peta.")
                            HStack {
                                Button("Mulai rekam") { nav.tab = .record }.buttonStyle(.borderedProminent)
                                Button("Impor file") { nav.tab = .routes }.buttonStyle(.bordered)
                            }
                        }.strideCard()
                    } else {
                        ForEach(rides) { ride in
                            NavigationLink { RideDetail(ride: ride, journal: journal) } label: {
                                ActivityFeedCard(ride: ride, journal: journal)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(.horizontal, 16).padding(.vertical, 12)
            }.background(Color.ink)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $budgetSheet) { BudgetEditor(course: $0) }
            .sheet(isPresented: $selectingEvent) {
                NavigationStack {
                    List {
                        ForEach(courses) { course in
                            Button { eventID = course.id.uuidString; selectingEvent = false } label: {
                                VStack(alignment: .leading) {
                                    Text(course.name)
                                    Text(RideFormat.km(course.meters)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if event != nil { Button("Lepas pilihan") { eventID = ""; selectingEvent = false } }
                    }.navigationTitle("Pilih rute event")
                        .toolbar { Button("Tutup") { selectingEvent = false } }
                }.presentationDetents([.medium,.large])
            }
        }
    }

    private var eventCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Event berikutnya").font(.custom("Outfit-SemiBold", size: 14)).foregroundStyle(Color.signal)
            if let event {
                Text(event.name).font(BrandFont.heading)
                if let eventStats {
                    Text(RideFormat.km(eventStats.meters) + " · naik " + RideFormat.ascent(eventStats.ascent)).font(BrandFont.label)
                    if eventStats.elevation.count >= 2 { ElevationChart(stats: eventStats, compact: true) }
                    Divider()
                    if let budget = event.budget {
                        let estimate = budget.estimate(meters: eventStats.meters)
                        let margin = Double(budget.limitMinutes * 60) - estimate
                        Text("Estimasi finis " + RideFormat.words(estimate) + " setelah start").font(BrandFont.heading)
                        Text(margin == 0 ? "Tepat di batas waktu" : (margin > 0 ? "Cadangan " : "Lewat batas ") + RideFormat.words(abs(margin)))
                            .foregroundStyle(margin < 0 ? Color.red : margin > 0 ? Color.green : Color.brandText)
                        Text(RideFormat.number(budget.speedKMH) + " km/j bergerak · " + String(budget.stopMinutes) + " menit berhenti")
                            .font(BrandFont.body).foregroundStyle(Color.muted)
                    } else { Text("Atur batas waktu, kecepatan, dan jeda untuk melihat estimasi finis.").foregroundStyle(Color.muted) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack { eventActions(event) }
                    VStack(alignment: .leading) { eventActions(event) }
                }
                Button("Rekam event ini") { prepare(event) }
            } else {
                Text(courses.isEmpty ? "Belum ada rute tersimpan" : "Pilih rute eventmu").font(BrandFont.heading)
                Text(courses.isEmpty ? "Buat atau impor rute di Peta, lalu pilih di sini." : "Lihat profil elevasi dan cek apakah rencana finis masih masuk COT.")
                    .foregroundStyle(Color.muted)
                Button(courses.isEmpty ? "Buka Peta" : "Pilih rute") {
                    if courses.isEmpty { nav.tab = .routes } else { selectingEvent = true }
                }.buttonStyle(.bordered)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }.strideCard()
        .task(id: event?.geometry) {
            eventStats = nil
            guard let data = event?.geometry else { return }
            let result = await Task.detached {
                (try? JSONDecoder().decode(RouteShape.self, from: data)).map { RouteStats($0.samples) }
            }.value
            if !Task.isCancelled { eventStats = result }
        }
    }

    @ViewBuilder private func eventActions(_ event: SavedCourse) -> some View {
        Button(event.budget.map { String(format: "COT finis · %d:%02d", $0.limitMinutes/60, $0.limitMinutes%60) } ?? "Atur COT finis") { budgetSheet = event }
        Button("Ganti rute") { selectingEvent = true }
    }

    private var trainingCard: some View {
        let fit = ActivityInsights.fitness(rides, rest: restHR, maxHR: maxHR, female: female)
        let today = Date.now
        let c = ActivityInsights.calendar
        let monday = c.dateInterval(of: .weekOfYear, for: today)!.start
        let days = (0..<7).map { c.date(byAdding: .day, value: $0, to: monday)! }
        let daily = days.map { d in fit.first { $0.day == d }?.load ?? 0 }
        let session = (try? plans.first?.sessions())?.first { c.isDate($0.date, inSameDayAs: today) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("BEBAN LATIHAN MINGGU INI").font(BrandFont.label).foregroundStyle(Color.muted)
                Spacer()
                Text(RideFormat.number(daily.reduce(0,+), digits: 0)).font(BrandFont.figure)
                Text("TRIMP").font(BrandFont.label).foregroundStyle(Color.signal)
            }
            let lastMonday = c.date(byAdding: .day, value: -7, to: monday)!
            let previous = fit.filter { $0.day >= lastMonday && $0.day < monday }.reduce(0) { $0 + $1.load }
            Text(previous > 0 ? "Minggu lalu " + RideFormat.number(previous,digits:0) + " · " + RideFormat.number(daily.reduce(0,+) / previous * 100,digits:0) + "% dari minggu lalu" : "Minggu lalu belum ada latihan tercatat")
                .font(BrandFont.body).foregroundStyle(Color.muted)
            HStack {
                ForEach(days.indices, id: \.self) { i in
                    VStack {
                        ZStack(alignment: .bottom) {
                            Capsule().fill(Color.surfaceHigh).frame(height: 72)
                            Capsule().fill(Color.signal).frame(height: daily[i] > 0 ? max(6, 72 * daily[i] / max(1,daily.max() ?? 1)) : 3)
                        }.frame(width: 20)
                        Text(["Sen","Sel","Rab","Kam","Jum","Sab","Min"][i]).font(BrandFont.label)
                    }.frame(maxWidth: .infinity).accessibilityLabel("\(days[i].formatted(date: .abbreviated, time: .omitted)), \(Int(daily[i])) TRIMP")
                }
            }
            Divider()
            if let session {
                Text("LATIHAN HARI INI").font(BrandFont.label).foregroundStyle(Color.signal)
                Text(session.workout.title).font(BrandFont.heading)
                if rides.contains(where: { $0.workoutID == session.id }) { Text("Sudah dikayuh hari ini") }
                else {
                    Button("Kayuh sesi ini") {
                        var plan = journal.plan
                        if plan.sport != session.workout.sport { plan.route = nil; plan.budget = nil }
                        plan.sport = session.workout.sport
                        plan.workout = session.workout
                        do { try journal.configure(plan); nav.tab = .record } catch { self.error = error.localizedDescription }
                    }
                }
            } else { Text("Belum ada sesi terjadwal hari ini.").foregroundStyle(Color.muted) }
            Button("Buka Latihan") { nav.tab = .training }
            if let last = fit.last, !rides.isEmpty {
                DisclosureGroup("Fitness, fatigue dan form") {
                    HStack {
                        BrandMetric(label: "Fitness", value: RideFormat.number(last.fitness))
                        BrandMetric(label: "Fatigue", value: RideFormat.number(last.fatigue))
                        BrandMetric(label: "Form", value: RideFormat.number(last.form))
                    }
                    Chart(fit) { day in
                        LineMark(x: .value("Hari",day.day), y: .value("Nilai",day.fitness)).foregroundStyle(by: .value("Seri","Fitness"))
                        LineMark(x: .value("Hari",day.day), y: .value("Nilai",day.fatigue)).foregroundStyle(by: .value("Seri","Fatigue"))
                        LineMark(x: .value("Hari",day.day), y: .value("Nilai",day.form)).foregroundStyle(by: .value("Seri","Form"))
                    }.frame(height: 120).accessibilityLabel("Beban latihan dalam 42 hari terakhir")
                    Text("Estimasi saat data HR tidak tersedia").font(BrandFont.label).foregroundStyle(Color.muted)
                }
            }
        }.strideCard()
    }
    private func prepare(_ event: SavedCourse) {
        do {
            let route = try event.read()
            var plan = journal.plan
            if plan.sport != route.sport { plan.workout = nil }
            plan.sport = route.sport
            plan.route = route
            plan.budget = event.budget
            try journal.configure(plan)
            error = nil
            nav.tab = .record
        } catch { self.error = error.localizedDescription }
    }
}

private struct ActivityFeedCard: View {
    let ride: Ride
    let journal: RideJournal
    @State private var path: [TrackSegment] = []
    @AppStorage("privacy.zone") private var zone = Data()
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RideRow(ride: ride)
            if !path.isEmpty {
                TrackMap(segments: path, follow: false, emptyMessage: "").frame(height: 190)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }.strideCard().task(id: zone) { path = (try? journal.visiblePath(for: ride, zone: zone)) ?? [] }
    }
}
