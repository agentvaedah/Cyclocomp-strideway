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
    @AppStorage("athlete.weeklyKM") private var goal = 75
    @State private var budgetSheet: SavedCourse?
    @State private var error: String?

    private var event: SavedCourse? { courses.first { $0.id.uuidString == eventID } }
    private var week: [Ride] {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return rides.filter { interval.contains($0.started) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image("Brand").resizable().scaledToFit().frame(width: 130).accessibilityLabel("Strideway")
                        Text(athlete.isEmpty ? "Minggu ini" : "Minggu ini, \(athlete)").font(.headline)
                        let distance = week.reduce(0) { $0 + $1.meters }
                        Text(RideFormat.km(distance)).font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                        ProgressView(value: min(1, distance / Double(max(goal, 1) * 1000))).tint(Color.signal)
                            .accessibilityLabel("Progres target mingguan")
                        Text("\(week.count) aktivitas · \(RideFormat.duration(week.reduce(0) { $0 + $1.elapsed })) · target \(goal) km")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                }.listRowBackground(Color.panel)
                Section("Event berikutnya") {
                    if courses.isEmpty {
                        Button("Tambahkan rute event di Peta") { nav.tab = .routes }
                    } else {
                        Picker("Pilih rute event", selection: Binding(get: { event?.id.uuidString ?? "" }, set: { eventID = $0 })) {
                            Text("Belum dipilih").tag("")
                            ForEach(courses) { Text($0.name).tag($0.id.uuidString) }
                        }
                    }
                    if let event {
                        LabeledContent("Jarak", value: RideFormat.km(event.meters))
                        LabeledContent("Total naik", value: RideFormat.ascent(event.ascent))
                        BudgetSummary(budget: event.budget, meters: event.meters)
                        Button("Atur target dan COT") { budgetSheet = event }
                        Button { prepare(event) } label: { Label("Rekam event ini", systemImage: "record.circle") }
                    }
                    if let error { Text(error) }
                }
                Section("Aktivitas terbaru") {
                    if rides.isEmpty {
                        Button { nav.tab = .record } label: { Label("Rekam aktivitas pertama", systemImage: "play.fill") }
                    }
                    ForEach(rides.prefix(4)) { ride in
                        NavigationLink { RideDetail(ride: ride, journal: journal) } label: { RideRow(ride: ride) }
                    }
                }
                Section { Button { nav.coach = true } label: { Label("Buka AI Coach", systemImage: "message") } }
            }
            .navigationTitle("Beranda")
            .sheet(item: $budgetSheet) { BudgetEditor(course: $0) }
        }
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
