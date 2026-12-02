import SwiftData
import SwiftUI

struct HistoryView: View {
    let journal: RideJournal
    @Query(filter: #Predicate<Ride> { $0.finished != nil }, sort: \Ride.started, order: .reverse)
    private var rides: [Ride]

    var body: some View {
        NavigationStack {
            List(rides) { ride in
                NavigationLink {
                    RideDetail(ride: ride, journal: journal)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ride.started, format: .dateTime.day().month(.wide).year().hour().minute())
                            .font(.headline)
                        Text("\(RideFormat.number(ride.meters / 1000, digits: 2)) km  ·  \(RideFormat.duration(ride.elapsed))")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Color.ink)
            .overlay {
                if rides.isEmpty {
                    ContentUnavailableView("Belum ada perjalanan", systemImage: "bicycle",
                                           description: Text("Perjalanan yang disimpan akan muncul di sini."))
                }
            }
            .navigationTitle("Riwayat")
        }
    }
}

private struct RideDetail: View {
    let ride: Ride
    let journal: RideJournal
    @State private var segments: [TrackSegment] = []
    @State private var loadFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(ride.started, format: .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
                    .font(.headline)
                RideMetrics(meters: ride.meters, elapsed: ride.elapsed, moving: ride.moving)
                    .padding().background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
                TrackMap(segments: segments, follow: false,
                         emptyMessage: loadFailed ? "Gagal membaca lintasan" : "Tanpa titik GPS")
                    .frame(height: 330)
                if loadFailed { Button("Coba lagi", action: load) }
            }
            .padding()
        }
        .background(Color.ink)
        .navigationTitle("Perjalanan")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
    }

    private func load() {
        do {
            segments = try journal.path(for: ride)
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}
