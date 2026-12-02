import SwiftData
import SwiftUI

struct RoutesView: View {
    let journal: RideJournal
    @Query(sort: \SavedCourse.created, order: .reverse) private var routes: [SavedCourse]
    @Environment(\.modelContext) private var context
    @State private var planner = false
    @State private var importing = false
    @State private var working = false
    @State private var error: String?
    @State private var deleteTarget: SavedCourse?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { planner = true } label: { Label("Rencanakan rute", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                    Button { importing = true } label: { Label("Impor GPX, TCX atau FIT", systemImage: "square.and.arrow.down") }
                        .disabled(working)
                    if working { ProgressView("Membaca lintasan…") }
                    if let error { Text(error).foregroundStyle(.secondary) }
                }
                Section("Rute tersimpan") {
                    if routes.isEmpty {
                        ContentUnavailableView("Belum ada rute", systemImage: "map",
                                               description: Text("Rencanakan perjalanan lewat jalan atau impor lintasan dari File."))
                    }
                    ForEach(routes) { route in
                        NavigationLink { CourseDetail(course: route, journal: journal) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(route.name).font(.headline)
                                Text("\(RideFormat.km(route.meters)) · \(Sport(rawValue: route.sportRaw)?.title ?? "Sepeda")")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button("Hapus", role: .destructive) { deleteTarget = route }
                        }
                    }
                }
            }
            .navigationTitle("Peta")
            .sheet(isPresented: $planner) { PlannerView() }
            .fileImporter(isPresented: $importing, allowedContentTypes: TrackDocuments.types) { result in
                guard case let .success(url) = result else { return }
                Task {
                    working = true
                    error = nil
                    defer { working = false }
                    do {
                        let shape = try await TrackDocuments.read(url, sport: journal.plan.sport)
                        let course = try SavedCourse(shape: shape)
                        try context.transaction { context.insert(course) }
                    } catch { self.error = "Impor gagal. \(error.localizedDescription)" }
                }
            }
            .confirmationDialog("Hapus rute dari perangkat?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
                Button("Hapus rute", role: .destructive) {
                    if let route = deleteTarget {
                        do { try context.transaction { context.delete(route) } }
                        catch { self.error = "Rute gagal dihapus." }
                    }
                    deleteTarget = nil
                }
                Button("Batal", role: .cancel) { deleteTarget = nil }
            }
        }
    }
}
