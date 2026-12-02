import SwiftUI

struct RecordingView: View {
    let recorder: Recorder
    private var journal: RideJournal { recorder.journal }
    @Environment(\.openURL) private var openURL
    @Environment(AppNav.self) private var nav
    @State private var confirmFinish = false
    @ScaledMetric private var speedSize: CGFloat = 64

    private var status: String {
        if recorder.storageFailed { return "Belum tersimpan" }
        if journal.isRecording { return "Merekam" }
        if recorder.recovered { return "Sesi dipulihkan" }
        if journal.ride != nil { return "Dijeda" }
        return "Siap"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image("Brand").resizable().scaledToFit().frame(width: 145)
                    .accessibilityLabel("Strideway")
                HStack(alignment: .firstTextBaseline) {
                    Text("Rekam").font(.largeTitle.bold())
                    Spacer()
                    Label(status, systemImage: journal.isRecording ? "record.circle.fill" : "circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(journal.isRecording ? Color.signal : .secondary)
                }
                if journal.ride == nil {
                    Picker("Olahraga", selection: Binding(get: { journal.plan.sport }, set: { sport in
                        if sport != journal.plan.sport { try? journal.configure(SessionPlan(sport: sport)) }
                    })) {
                        ForEach(Sport.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                    }.pickerStyle(.segmented)
                } else {
                    Label(journal.plan.sport.title, systemImage: journal.plan.sport.icon)
                }
                if journal.plan.route == nil && journal.ride == nil {
                    Button("Pilih rute dari Peta") { nav.tab = .routes }
                }
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Kecepatan", systemImage: "speedometer").metricLabel()
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(RideFormat.number(journal.speed(at: timeline.date) * 3.6))
                                .font(.system(size: speedSize, weight: .bold, design: .rounded))
                                .monospacedDigit().minimumScaleFactor(0.6)
                            Text("km/jam").font(.headline).foregroundStyle(.secondary)
                        }
                        Divider()
                        RideMetrics(meters: journal.ride?.meters ?? 0, elapsed: journal.elapsed(),
                                    moving: journal.ride?.moving ?? 0)
                        if let route = journal.plan.route {
                            Divider()
                            Label(route.name, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(.headline)
                            if let away = journal.ride?.awayFromRoute, away > 75 {
                                Text("Di luar rute · \(RideFormat.number(away, digits: 0)) m dari jalur").foregroundStyle(.orange)
                            } else if let progress = journal.ride?.alongRoute, let matcher = journal.matcher {
                                Text("Sisa rute · \(RideFormat.km(max(0, matcher.total - progress)))")
                            }
                            if let budget = journal.plan.budget {
                                let time = journal.ride.map { max(0, timeline.date.timeIntervalSince($0.started)) } ?? 0
                                let remaining = Double(budget.limitMinutes * 60) - time
                                Text("\(remaining >= 0 ? "Sisa COT" : "Lewat COT") · \(RideFormat.duration(abs(remaining)))")
                                    .monospacedDigit()
                            }
                            if journal.ride == nil {
                                Button("Lepas rute") {
                                    var plan = journal.plan
                                    plan.route = nil
                                    plan.budget = nil
                                    try? journal.configure(plan)
                                }
                            }
                        }
                        if let workout = journal.plan.workout {
                            Divider()
                            Label(workout.title, systemImage: "timer").font(.headline)
                            if let interval = workout.current(at: journal.elapsed()) {
                                Text("\(interval.index)/\(workout.steps.count) · \(interval.step.label) · RPE \(interval.step.effort)/10")
                                Text("Sisa interval · \(RideFormat.duration(interval.remaining))").monospacedDigit()
                            } else { Text("Semua interval selesai.") }
                            if journal.ride == nil {
                                Button("Lepas latihan") {
                                    var plan = journal.plan
                                    plan.workout = nil
                                    try? journal.configure(plan)
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))

                Text("Lintasan").font(.title3.bold())
                TrackMap(segments: journal.path, follow: true,
                         emptyMessage: journal.isRecording ? "Menunggu titik GPS" : "Lintasan muncul saat merekam",
                         planned: journal.plannedPath)
                    .id(journal.planRevision)
                    .frame(height: 204)
                if journal.ride != nil {
                    LabeledContent("Elevasi saat ini", value: RideFormat.ascent(journal.ride?.lastAltitude))
                    LabeledContent("Total naik", value: RideFormat.ascent(journal.ride?.ascentMeters))
                }
                if recorder.recovered {
                    Label("Sesi sebelumnya dipulihkan. Lanjutkan dari sini atau simpan perjalanan.",
                          systemImage: "arrow.counterclockwise.circle")
                        .font(.subheadline)
                }
                if let notice = recorder.notice {
                    Text(notice).font(.subheadline)
                }
                if recorder.needsSettings || (journal.isRecording && recorder.reducedAccuracy) {
                    if journal.isRecording && recorder.reducedAccuracy {
                        Text("Aktifkan Lokasi Tepat agar titik GPS cukup akurat.").font(.subheadline)
                    }
                    Button("Buka Pengaturan Lokasi") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 650)
        }
        .background(Color.ink)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                if journal.isRecording {
                    Button { nav.locked = true } label: { Label("Kunci sentuhan", systemImage: "lock") }
                        .buttonStyle(.bordered)
                }
                controls
            }.padding(.horizontal, 20).padding(.vertical, 10).background(Color.ink)
        }
        .confirmationDialog("Simpan dan akhiri perjalanan?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Simpan perjalanan") { recorder.finish() }
            Button("Batal", role: .cancel) {}
        }
    }

    @ViewBuilder private var controls: some View {
        if recorder.storageFailed {
            action("Coba simpan lagi", icon: "externaldrive", primary: true, run: recorder.retrySave)
        } else {
            HStack(spacing: 10) {
                if journal.isRecording {
                    action("Jeda", icon: "pause.fill", primary: true, run: recorder.pause)
                } else {
                    let title = recorder.waitingForPermission ? "Menunggu izin" :
                                (journal.ride == nil ? "Mulai merekam" : "Lanjutkan")
                    action(title, icon: "play.fill", primary: true, run: recorder.requestStart)
                        .disabled(recorder.waitingForPermission)
                }
                if journal.ride != nil {
                    action("Selesai", icon: "stop.fill", primary: false) { confirmFinish = true }
                }
            }
        }
    }

    private func action(_ title: String, icon: String, primary: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(primary ? Color.white : .brandText)
                .background(primary ? Color.signal : .panel, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct RideMetrics: View {
    let meters: Double
    let elapsed: TimeInterval
    let moving: TimeInterval
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                                 : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout {
            metric("Jarak", RideFormat.number(meters / 1000, digits: 2) + " km")
            metric("Durasi", RideFormat.duration(elapsed))
            metric("Bergerak", RideFormat.duration(moving))
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).metricLabel()
            Text(value).font(.headline.monospacedDigit()).minimumScaleFactor(0.65).lineLimit(1)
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
