import SwiftData
import SwiftUI

@main
struct StridewayApp: App {
    var body: some Scene {
        WindowGroup {
            RecorderRoot()
                .environment(\.locale, Locale(identifier: "id_ID"))
                .preferredColorScheme(.dark)
        }
    }
}

private struct RecorderRoot: View {
    @State private var recorder: Recorder?
    @State private var failed = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let recorder {
                TabView {
                    RecordingView(recorder: recorder)
                        .tabItem { Label("Rekam", systemImage: "record.circle") }
                    HistoryView(journal: recorder.journal)
                        .tabItem { Label("Riwayat", systemImage: "clock.arrow.circlepath") }
                }
                .modelContainer(recorder.journal.container)
                .tint(.signal)
            } else if failed {
                ContentUnavailableView {
                    Label("Penyimpanan tidak tersedia", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Buka kunci iPhone dan periksa ruang penyimpanan.")
                } actions: {
                    Button("Coba lagi", action: load)
                }
            } else {
                ProgressView("Membuka rekaman…")
            }
        }
        .task { if recorder == nil { load() } }
        .onChange(of: phase) { _, phase in
            if phase != .active { recorder?.checkpoint() }
        }
    }

    private func load() {
        do {
            let config = ModelConfiguration(cloudKitDatabase: .none)
            try FileManager.default.createDirectory(at: config.url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            let container = try ModelContainer(for: Ride.self, TrackPoint.self, configurations: config)
            recorder = try Recorder(journal: RideJournal(container: container))
            failed = false
        } catch {
            failed = true
        }
    }
}

extension Color {
    static let signal = Color(red: 1, green: 79 / 255, blue: 0)
    static let ink = Color(red: 10 / 255, green: 10 / 255, blue: 11 / 255)
    static let panel = Color(red: 21 / 255, green: 22 / 255, blue: 26 / 255)
}

enum RideFormat {
    static func number(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.locale(Locale(identifier: "id_ID")).precision(.fractionLength(digits)))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let value = Int(max(0, seconds))
        if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}
