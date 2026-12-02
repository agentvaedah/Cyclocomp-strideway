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
    @State private var nav = AppNav()
    @AppStorage("record.autoLock") private var autoLock = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let recorder {
                TabView(selection: $nav.tab) {
                    HomeView(journal: recorder.journal)
                        .tabItem { Label("Beranda", systemImage: "house") }.tag(AppTab.home)
                    RoutesView(journal: recorder.journal)
                        .tabItem { Label("Peta", systemImage: "map") }.tag(AppTab.routes)
                    RecordingView(recorder: recorder)
                        .tabItem { Label("Rekam", systemImage: "record.circle") }.tag(AppTab.record)
                    TrainingView(journal: recorder.journal)
                        .tabItem { Label("Latihan", systemImage: "figure.run") }.tag(AppTab.training)
                    ProfileView(journal: recorder.journal)
                        .tabItem { Label("Profil", systemImage: "person.crop.circle") }.tag(AppTab.profile)
                }
                .allowsHitTesting(!nav.locked).accessibilityHidden(nav.locked)
                .overlay { if nav.locked { TouchShield { nav.locked = false } } }
                .sheet(isPresented: $nav.coach) { CoachView(journal: recorder.journal) }
                .onChange(of: recorder.journal.isRecording) { _, active in
                    nav.locked = active && autoLock
                    if nav.locked { nav.tab = .record }
                }
                .environment(nav)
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
            let container = try ModelContainer(for: Ride.self, TrackPoint.self, SavedCourse.self, TrainingPlan.self,
                                               BikePart.self, BikeService.self, configurations: config)
            let journal = try RideJournal(container: container)
            if journal.ride != nil { nav.tab = .record }
            else if let raw = UserDefaults.standard.string(forKey: "athlete.defaultSport"), let sport = Sport(rawValue: raw) {
                try journal.configure(SessionPlan(sport: sport))
            }
            recorder = Recorder(journal: journal)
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
