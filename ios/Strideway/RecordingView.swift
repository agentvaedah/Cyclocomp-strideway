import SwiftUI

struct RecordingView: View {
    let recorder: Recorder
    private var journal: RideJournal { recorder.journal }
    @Environment(\.openURL) private var openURL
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
                    }
                }
                .padding(18)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))

                Text("Lintasan").font(.title3.bold())
                TrackMap(segments: journal.path, follow: true,
                         emptyMessage: journal.isRecording ? "Menunggu titik GPS" : "Lintasan muncul saat merekam")
                    .frame(height: 204)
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
        .safeAreaInset(edge: .bottom) { controls.padding(.horizontal, 20).padding(.vertical, 10).background(Color.ink) }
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
                .foregroundStyle(primary ? Color.ink : .white)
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
