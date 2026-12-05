import SwiftData
import SwiftUI

@main
struct StridewayApp: App {
    @AppStorage("appearance.theme") private var theme = AppTheme.system
    var body: some Scene {
        WindowGroup {
            RecorderRoot()
                .environment(\.locale, Locale(identifier: "id_ID"))
                .preferredColorScheme(theme.scheme)
                .font(BrandFont.body)
        }
    }
}

private struct RecorderRoot: View {
    @State private var recorder: Recorder?
    @State private var failed = false
    @State private var splash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mapAccess = MapboxAccess()
    @State private var nav = AppNav()
    @AppStorage("record.autoLock") private var autoLock = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let recorder {
                VStack(spacing: 0) {
                    TabView(selection: $nav.tab) {
                        HomeView(journal: recorder.journal)
                            .toolbar(.hidden, for: .tabBar).tag(AppTab.home)
                        RoutesView(journal: recorder.journal)
                            .toolbar(.hidden, for: .tabBar).tag(AppTab.routes)
                        RecordingView(recorder: recorder)
                            .toolbar(.hidden, for: .tabBar).tag(AppTab.record)
                        TrainingView(journal: recorder.journal)
                            .toolbar(.hidden, for: .tabBar).tag(AppTab.training)
                        ProfileView(journal: recorder.journal)
                            .toolbar(.hidden, for: .tabBar).tag(AppTab.profile)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    StridewayTabBar(selection: $nav.tab, recording: recorder.journal.isRecording)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .allowsHitTesting(!nav.locked && !splash).accessibilityHidden(nav.locked || splash)
                .overlay { if splash { LaunchSplash { splash = false } } }
                .overlay { if nav.locked { TouchShield { nav.locked = false } } }
                .sheet(isPresented: $nav.coach) { CoachView(journal: recorder.journal) }
                .onChange(of: recorder.journal.isRecording) { _, active in
                    nav.locked = active && autoLock
                    if nav.locked { nav.tab = .record }
                }
                .environment(mapAccess)
                .environment(nav)
                .environment(recorder.sensors)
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
            if phase == .active { mapAccess.reload() } else { recorder?.checkpoint() }
        }
    }

    private func load() {
        do {
            let config = ModelConfiguration(cloudKitDatabase: .none)
            try FileManager.default.createDirectory(at: config.url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            let container = try ModelContainer(for: Ride.self, TrackPoint.self, SavedCourse.self, TrainingPlan.self,
                                               BikePart.self, BikeService.self, CoachEntry.self, configurations: config)
            let journal = try RideJournal(container: container)
            if journal.ride != nil { nav.tab = .record }
            else if let raw = UserDefaults.standard.string(forKey: "athlete.defaultSport"), let sport = Sport(rawValue: raw) {
                try journal.configure(SessionPlan(sport: sport))
            }
            splash = journal.ride == nil && !reduceMotion
            recorder = Recorder(journal: journal)
            failed = false
        } catch {
            failed = true
        }
    }
}

enum RideFormat {
    static func number(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.locale(Locale(identifier: "id_ID")).precision(.fractionLength(digits)))
    }

    static func words(_ seconds: Double) -> String {
        if seconds > 0 && seconds < 1 { return "<1 dtk" }
        let total = Int(max(0,seconds))
        let parts = [(total/3600,"jam"), (total/60%60,"mnt"), (total%60,"dtk")].filter { $0.0 > 0 }
        return parts.isEmpty ? "0 dtk" : parts.map { String($0.0) + " " + $0.1 }.joined(separator: " ")
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let value = Int(max(0, seconds))
        if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}
