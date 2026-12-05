import CoreLocation
import SwiftData
import SwiftUI

struct RecordingView: View {
    let recorder: Recorder
    private var journal: RideJournal { recorder.journal }
    @Environment(\.openURL) private var openURL
    @Environment(AppNav.self) private var nav
    @AppStorage("athlete.ftp") private var ftp = 200
    @AppStorage("map.base") private var base = BaseMap.standard
    @AppStorage("map.lanes") private var lanes = false
    @Query(sort: \SavedCourse.name) private var routes: [SavedCourse]
    @State private var following = true
    @State private var focus: MapFocus?
    @State private var revision = UUID()
    @State private var mapError: String?
    @State private var profile: RouteProfile?
    @State private var details = false
    @State private var pickRoute = false
    @State private var confirmFinish = false
    @ScaledMetric private var speedSize: CGFloat = 44

    private var status: String {
        if recorder.storageFailed { return "Belum tersimpan" }
        if journal.isRecording { return "Merekam" }
        if recorder.recovered { return "Sesi dipulihkan" }
        if journal.ride != nil { return "Dijeda" }
        return "Siap"
    }
    private var rider: CLLocationCoordinate2D? { recorder.position ?? journal.path.last?.coordinates.last }

    var body: some View {
        if journal.ride == nil {
            StandbyView(recorder: recorder)
        } else {
            live
        }
    }

    private var live: some View {
        ExploreMap(base: base, pitched: false, cycleLanes: lanes, showPOI: false, geometry: journal.path,
                   planned: journal.plannedPath, compact: true, rider: rider, onGesture: { following = false },
                   revision: revision, focus: focus, onTap: { _ in }, onMove: { _ in }, onError: { mapError = $0 })
            .accessibilityLabel("Peta lintasan")
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) { top }
            .overlay(alignment: .bottom) { bottom }
            .onChange(of: journal.path.last?.coordinates.count, initial: true) { _, _ in revision = UUID() }
            .onChange(of: journal.path.count) { _, _ in revision = UUID() }
            .onChange(of: journal.planRevision, initial: true) { _, _ in
                revision = UUID()
                profile = journal.plan.route.flatMap { RouteProfile(RouteStats($0.samples)) }
            }
            .onChange(of: rider?.latitude, initial: true) { _, _ in follow() }
            .onChange(of: rider?.longitude) { _, _ in follow() }
            .onChange(of: base) { _, _ in mapError = nil }
            .sheet(isPresented: $details) { NavigationStack { detail }.presentationDetents([.medium, .large]) }
            .sheet(isPresented: $pickRoute) { routePicker.presentationDetents([.medium, .large]) }
            .alert("Selesai merekam?", isPresented: $confirmFinish) {
                Button("Simpan") { recorder.finish() }
                Button("Buang tanpa simpan", role: .destructive) { recorder.discard() }
                Button("Lanjut rekam", role: .cancel) {}
            } message: {
                Text("Simpan untuk menambah aktivitas ke Home, atau buang jika rekaman ini tidak dipakai. Rekaman yang dibuang tidak bisa dikembalikan.")
            }
    }

    private func follow() {
        guard following, let rider else { return }
        focus = MapFocus(points: [rider], keepZoom: true)
    }

    private var top: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(alignment: .leading, spacing: 8) {
                if journal.plan.route != nil { banner }
                HStack(alignment: .top) {
                    speedCard(at: timeline.date)
                    Spacer()
                    VStack(spacing: 8) {
                        round("location.fill", "Posisi sekarang", active: following) {
                            following = true
                            if let rider { focus = MapFocus(points: [rider]) }
                            else { recorder.notice = "Posisi sekarang belum tersedia. Menunggu GPS." }
                        }
                        round("arrow.triangle.turn.up.right.diamond", journal.plan.route == nil ? "Navigasi ke rute" : "Ganti rute",
                              active: journal.plan.route != nil) { pickRoute = true }
                        round("chart.bar", "Metrik lengkap", active: false) { details = true }
                    }
                }
                if let budget = journal.plan.budget, let ride = journal.ride {
                    let left = Double(budget.limitMinutes * 60) - max(0, timeline.date.timeIntervalSince(ride.started))
                    chip((left >= 0 ? "Sisa COT · " : "Lewat COT · ") + RideFormat.duration(abs(left)), warn: left < 0)
                }
                if let workout = journal.plan.workout {
                    if let interval = workout.current(at: journal.elapsed()) {
                        chip("\(interval.index)/\(workout.steps.count) · \(interval.step.label) · \(interval.step.target(ftp: ftp)) · \(RideFormat.duration(interval.remaining))")
                    } else { chip(workout.title + " · semua interval selesai") }
                }
            }
            .padding(.horizontal, 10).padding(.top, 6)
        }
    }

    @ViewBuilder private var banner: some View {
        let ride = journal.ride, progress = ride?.alongRoute, total = journal.matcher?.total ?? 0
        let off = journal.guidance?.offRoute == true
        let cues = progress.map { journal.guidance?.upcoming(at: $0) ?? [] } ?? []
        // Progress is projected from up to 50 m away, so arrival also needs the rider at the finish itself.
        let arrived = !off && progress.map { total - $0 < 30 } == true && (ride?.awayFromRoute ?? .infinity) <= 30
        let title: String = if off { "Keluar rute · " + Self.distance(ride?.awayFromRoute ?? 0) }
            else if progress == nil { "Menunggu GPS untuk navigasi" }
            else if arrived { "Sampai di tujuan" }
            else if let cue = cues.first { Self.distance(max(0, cue.position - progress!)) + " · " + cue.words }
            else { "Ikuti rute" }
        let symbol = off ? "location.slash" : arrived ? "flag.checkered" : progress == nil ? "location.viewfinder" : cues.first?.symbol ?? "arrow.up"
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.title.bold()).foregroundStyle(off ? Color.red : .white)
                    .frame(width: 48, height: 48).background(off ? Color.white : Color.signal, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(BrandFont.heading).lineLimit(2).minimumScaleFactor(0.7)
                    if off { Text(recorder.routeStatus ?? "Kembali ke garis rute, atau tunggu rute dihitung ulang").font(.caption) }
                    else if progress == nil { Text("Rute " + Self.distance(total) + " · belokan muncul setelah posisi ditemukan").font(.caption) }
                }
                Spacer(minLength: 0)
            }
            if !off, !arrived, let progress {
                ProgressView(value: total > 0 ? min(1, progress / total) : 0).tint(.signal)
                HStack {
                    let speed = ride.map { $0.moving > 30 ? $0.meters / $0.moving : 0 } ?? 0
                    Text("Sisa " + Self.distance(max(0, total - progress)) + (speed > 1 ? " · tiba " + RideFormat.duration((total - progress) / speed) : ""))
                    Spacer()
                    if cues.count > 1 { Label("lalu " + cues[1].words.lowercased(), systemImage: cues[1].symbol) }
                }.font(.caption).lineLimit(1)
            }
        }
        .padding(10)
        .foregroundStyle(off ? Color.white : Color.brandText)
        .background(off ? AnyShapeStyle(Color.red) : AnyShapeStyle(.regularMaterial), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    static func climb(_ profile: RouteProfile, from meters: Double) -> String {
        guard profile.complete else { return "Elevasi rute tidak lengkap" }
        let left = profile.remainingGain(from: meters)
        var text = left >= 1 ? "▲ " + RideFormat.number(left, digits: 0) + " m lagi" : "Tanjakan selesai"
        if let next = profile.nextClimb(from: meters) {
            let grade = "tanjakan " + RideFormat.number(next.grade, digits: 0) + "%"
            text += " · " + (next.away < 10 ? grade + " sekarang" : grade + " dalam " + distance(next.away))
        }
        return text
    }

    static func distance(_ meters: Double) -> String {
        meters >= 1000 ? RideFormat.number(meters / 1000) + " km" : String(Int((meters / 10).rounded()) * 10) + " m"
    }

    private func speedCard(at date: Date) -> some View {
        let running = journal.plan.sport == .run, speed = journal.speed(at: date)
        return VStack(alignment: .leading, spacing: 2) {
            Label(status, systemImage: journal.isRecording ? "record.circle.fill" : "pause.circle")
                .font(.caption.weight(.semibold)).foregroundStyle(Color.signal)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(running ? (speed > 0.4 ? RideFormat.duration(1000 / speed) : "—") : RideFormat.number(speed * 3.6))
                    .font(.custom("StridewaySans-BoldItalic", size: speedSize, relativeTo: .largeTitle)).monospacedDigit()
                Text(running ? "min/km" : "km/jam").font(BrandFont.label)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityLabel((running ? "Pace " : "Kecepatan ") + (running ? RideFormat.duration(speed > 0.4 ? 1000 / speed : 0) : RideFormat.number(speed * 3.6)))
    }

    private func round(_ symbol: String, _ label: String, active: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(active ? Color.signal : .brandText)
                .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private func chip(_ text: String, warn: Bool = false) -> some View {
        Text(text).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(warn ? Color.white : .brandText)
            .background(warn ? AnyShapeStyle(Color.red) : AnyShapeStyle(.regularMaterial), in: Capsule())
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            if let text = mapError ?? recorder.notice ?? (recorder.recovered ? "Sesi sebelumnya dipulihkan. Lanjutkan atau selesaikan." : nil) {
                chip(text).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            if journal.isRecording && recorder.reducedAccuracy { chip("Aktifkan Lokasi Tepat agar titik GPS cukup akurat.") }
            if recorder.needsSettings || (journal.isRecording && recorder.reducedAccuracy) {
                Button("Buka Pengaturan Lokasi") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.buttonStyle(.borderedProminent).controlSize(.small)
            }
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                VStack(spacing: 6) {
                    if let profile {
                        // Off route the marker is hidden, while the text keeps the last matched position.
                        let matched = journal.ride?.alongRoute
                        ElevationStrip(profile: profile, progress: journal.guidance?.offRoute == true ? nil : matched).frame(height: 54)
                        HStack {
                            Text(Self.climb(profile, from: matched ?? 0))
                            Spacer()
                            Text(RideFormat.km(profile.total))
                        }.font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                        Divider()
                    }
                    RideMetrics(meters: journal.ride?.meters ?? 0, elapsed: journal.elapsed(), moving: journal.ride?.moving ?? 0,
                                heartRate: recorder.sensors.value("hr", at: tick.date).map { RideFormat.number($0, digits: 0) + " bpm" } ?? "—",
                                small: true)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                // Larger sizes are available in Metrik lengkap, which has the whole screen.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
            controls
        }
        .padding(.horizontal, 10).padding(.bottom, 8)
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 8) {
            if recorder.storageFailed {
                action("Coba simpan lagi", icon: "externaldrive", primary: true, run: recorder.retrySave)
            } else {
                if journal.isRecording {
                    Button { nav.locked = true } label: {
                        Image(systemName: "lock").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Kunci sentuhan")
                    action("Jeda", icon: "pause.fill", primary: true, run: recorder.pause)
                } else {
                    action(recorder.waitingForPermission ? "Menunggu izin" : "Lanjutkan", icon: "play.fill", primary: true,
                           run: recorder.requestStart).disabled(recorder.waitingForPermission)
                }
                action("Selesai", icon: "stop.fill", primary: false) { confirmFinish = true }
            }
        }
        .padding(6)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
    }

    private func action(_ title: String, icon: String, primary: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).frame(minHeight: 44)
                .foregroundStyle(primary ? Color.white : .brandText)
                .background(primary ? Color.signal : .panel, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var routePicker: some View {
        NavigationStack {
            List {
                if journal.plan.route != nil {
                    Button("Hentikan navigasi", role: .destructive) { recorder.follow(nil, budget: nil); pickRoute = false }
                }
                Section("Rute tersimpan") {
                    if routes.isEmpty { Text("Belum ada rute. Buat atau impor rute di tab Peta.") }
                    ForEach(routes) { course in
                        Button(course.name + " · " + RideFormat.km(course.meters)) {
                            if let route = try? course.read() { recorder.follow(route, budget: course.budget); following = true }
                            else { recorder.notice = "Rute tidak dapat dibuka." }
                            pickRoute = false
                        }
                    }
                }
            }
            .navigationTitle("Navigasi").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Tutup") { pickRoute = false } }
        }
    }

    private var detail: some View {
        List {
            if let ride = journal.ride {
                LabeledContent("Kecepatan rata-rata", value: RideFormat.number(ride.averageSpeedKMH) + " km/j")
                LabeledContent("Kecepatan maksimal", value: ride.maxSpeed.map { RideFormat.number($0 * 3.6) + " km/j" } ?? "—")
                LabeledContent("Elevasi saat ini", value: RideFormat.ascent(ride.lastAltitude))
                LabeledContent("Total naik", value: RideFormat.ascent(ride.ascentMeters))
            }
            if let route = journal.plan.route, let matcher = journal.matcher {
                LabeledContent("Rute", value: route.name)
                LabeledContent("Sisa rute", value: RideFormat.km(max(0, matcher.total - (journal.ride?.alongRoute ?? 0))))
            }
            if let workout = journal.plan.workout { LabeledContent("Latihan", value: workout.title) }
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let sensors = recorder.sensors
                let metrics = [("HR","hr","bpm"),("Cadence","cadence","rpm"),("Daya","power","W"),
                               ("Suhu","temp","°C"),("Tekanan","pressure","hPa"),("Kelembapan","humidity","%")]
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92))], alignment: .leading) {
                    ForEach(metrics, id: \.0) { label, key, unit in
                        BrandMetric(label: label, value: sensors.value(key, at: tick.date).map { RideFormat.number($0, digits: 0) } ?? "—", unit: unit)
                    }
                }
            }
        }
        .navigationTitle("Metrik").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Tutup") { details = false } }
    }
}

struct RideMetrics: View {
    let meters: Double
    let elapsed: TimeInterval
    let moving: TimeInterval
    var heartRate: String?
    var small = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Over the live map four stacked rows would cover the map controls, so large text wraps to two columns.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                                 : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        if small && typeSize.isAccessibilitySize {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                GridRow { metric("Jarak", RideFormat.number(meters / 1000, digits: 2) + " km"); metric("Durasi", RideFormat.duration(elapsed)) }
                GridRow { metric("Bergerak", RideFormat.duration(moving)); if let heartRate { metric("HR", heartRate) } }
            }
        } else { layout {
            metric("Jarak", RideFormat.number(meters / 1000, digits: 2) + " km")
            metric("Durasi", RideFormat.duration(elapsed))
            metric("Bergerak", RideFormat.duration(moving))
            if let heartRate { metric("HR", heartRate) }
        } }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: small ? 1 : 5) {
            if small { Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary) } else { Text(label).metricLabel() }
            Text(value).font((small ? Font.subheadline.weight(.bold) : .headline).monospacedDigit()).minimumScaleFactor(0.65).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func metricLabel() -> some View {
        font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
    }
}
