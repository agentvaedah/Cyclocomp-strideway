import SwiftData
import SwiftUI

struct StandbyView: View {
    let recorder: Recorder
    private var journal: RideJournal { recorder.journal }
    @AppStorage("map.base") private var base = BaseMap.standard
    @AppStorage("map.lanes") private var lanes = false
    @AppStorage("map.poi") private var poi = true
    @Environment(\.openURL) private var openURL
    @Environment(AppNav.self) private var nav
    @Query(sort: \SavedCourse.name) private var routes: [SavedCourse]
    @State private var pick = false
    @State private var focus: MapFocus?
    @State private var location = MapLocation()
    @State private var error: String?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            map
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            controls
        }

        .onChange(of: journal.planRevision, initial: true) { _,_ in
            if let route = journal.plan.route { focus = MapFocus(points: route.samples.map(\.coordinate)) }
        }
        .onChange(of: location.focus?.id) { _,_ in focus = location.focus }
        .sheet(isPresented: $pick) {
            NavigationStack {
                List {
                    ForEach(routes) { course in
                        Button(course.name + " · " + RideFormat.km(course.meters)) {
                            do {
                                let route = try course.read()
                                var plan = journal.plan
                                if plan.sport != route.sport { plan.workout = nil }
                                plan.sport = route.sport; plan.route = route; plan.budget = course.budget
                                try journal.configure(plan)
                            } catch { self.error = error.localizedDescription }
                            pick = false
                        }
                    }
                    Button("Buka Peta untuk buat atau impor rute") { pick = false; nav.tab = .routes }
                }.navigationTitle("Pilih rute").toolbar { Button("Tutup") { pick = false } }
            }.presentationDetents([.medium,.large])
        }
    }
    private var map: some View {
        ZStack(alignment: .topTrailing) {
            ExploreMap(base: base, pitched: false, cycleLanes: lanes, showPOI: poi, geometry: journal.plannedPath,
                       revision: journal.planRevision, focus: focus, onTap: { _ in }, onMove: { _ in }, onError: { error = $0 })
            Button(action: location.locate) {
                Image(systemName: "location").frame(width: 48,height: 48).background(Color.panel, in: Circle())
            }.padding(12).accessibilityLabel("Lokasi sekarang")
        }
    }

    @ViewBuilder private var controls: some View {
        ViewThatFits(in: .vertical) {
            panel.fixedSize(horizontal: false, vertical: true)
            ScrollView { panel }
        }
    }

    private var panel: some View {
        VStack(spacing: 8) {
                if let workout = journal.plan.workout {
                    attached(workout.title, symbol: "timer") { var plan = journal.plan; plan.workout = nil; try? journal.configure(plan) }
                }
                if let route = journal.plan.route {
                    attached(route.name + " · " + RideFormat.km(journal.matcher?.total ?? 0), symbol: "arrow.triangle.turn.up.right.diamond") {
                        var plan = journal.plan; plan.route = nil; plan.budget = nil; try? journal.configure(plan)
                    }
                    if let cue = journal.guidance?.cues.first {
                        Text(cue.words + " dalam " + RideFormat.km(cue.position)).font(BrandFont.label)
                    }
                }
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Button {
                        let next = journal.plan.sport == Sport.ride ? Sport.run : .ride
                        try? journal.configure(SessionPlan(sport: next))
                    } label: {
                        VStack { Image(systemName: journal.plan.sport.icon); Text(journal.plan.sport == .ride ? "Ride" : "Run") }
                            .frame(maxWidth: .infinity)
                    }
                    Button(action: recorder.requestStart) {
                        Text(recorder.waitingForPermission ? "Izin…" : "Mulai")
                            .font(BrandFont.heading).foregroundStyle(.white).frame(width: 96,height: 96).background(Color.signal, in: Circle())
                    }.disabled(recorder.waitingForPermission).accessibilityLabel("Mulai merekam")
                    Button { pick = true } label: {
                        VStack { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath"); Text(journal.plan.route == nil ? "Tambah rute" : "Ganti rute") }
                            .frame(maxWidth: .infinity)
                    }
                }
                if let text = recorder.notice ?? location.message ?? error { Text(text).font(BrandFont.label) }
                if recorder.needsSettings, let url = URL(string: UIApplication.openSettingsURLString) { Button("Buka Pengaturan Lokasi") { openURL(url) } }
                if recorder.storageFailed { Button("Coba simpan lagi", action: recorder.retrySave) }
            }.padding(14).background(Color.panel)
        }

    private func attached(_ title: String, symbol: String, clear: @escaping () -> Void) -> some View {
        HStack {
            Label(title, systemImage: symbol).font(BrandFont.heading)
            Spacer()
            Button(action: clear) { Image(systemName: "xmark.circle") }.accessibilityLabel("Lepas " + title)
        }
    }
}
