import Charts
import SwiftData
import SwiftUI

struct ElevationChart: View {
    let stats: RouteStats
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !compact { Label("Profil elevasi", systemImage: "mountain.2").font(.headline) }
            else if let low = stats.elevation.map(\.height).min(), let high = stats.elevation.map(\.height).max() {
                Text(RideFormat.number(low,digits:0) + " – " + RideFormat.number(high,digits:0) + " m").font(BrandFont.label)
            }
            if stats.elevation.count >= 2 {
                Chart(displaySamples) { sample in
                    LineMark(x: .value("Jarak (km)", sample.kilometers),
                             y: .value("Elevasi (m)", sample.height),
                             series: .value("Segmen", String(sample.section)))
                        .foregroundStyle(Color.signal)
                }
                .chartXScale(domain: 0...max(stats.meters / 1000, 0.001))
                .chartXAxis(compact ? .hidden : .automatic)
                .chartYAxis(compact ? .hidden : .automatic)
                .chartXAxisLabel(alignment: .center, spacing: compact ? 0 : nil) { if !compact { Text("Jarak (km)") } }
                .chartYAxisLabel { if !compact { Text("Elevasi (m)") } }
                .frame(height: compact ? 64 : 145)
                .accessibilityLabel("Grafik elevasi sepanjang rute. Total naik \(RideFormat.ascent(stats.ascent)).")
                if compact {
                    HStack { Text("0,00 km"); Spacer(); Text(RideFormat.km(stats.meters)) }.font(BrandFont.label)
                }
            } else {
                Text("Tidak cukup sampel elevasi pada lintasan ini.").foregroundStyle(.secondary)
            }
        }
    }
    private var displaySamples: [ProfileSample] {
        let all = stats.elevation, stride = max(1, all.count / 400)
        return all.enumerated().compactMap { index, point in
            index % stride == 0 || index == all.count - 1 ? point : nil
        }
    }
}

struct CourseDetail: View {
    let course: SavedCourse
    let journal: RideJournal
    @Environment(AppNav.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var shape: RouteShape?
    @State private var stats: RouteStats?
    @State private var sections: [TrackSegment] = []
    @State private var error: String?
    @State private var editingBudget = false
    @State private var editingStops = false

    var body: some View {
        List {
            if let shape, let stats {
                Section {
                    TrackMap(segments: sections, follow: false, emptyMessage: "Lintasan kosong")
                        .frame(height: 220).listRowInsets(EdgeInsets())
                    LabeledContent("Jarak", value: RideFormat.km(stats.meters))
                    LabeledContent("Total naik", value: RideFormat.ascent(stats.ascent))
                    LabeledContent("Sumber", value: shape.source)
                    ElevationChart(stats: stats)
                }
                Section("Event") {
                    BudgetSummary(budget: course.budget, meters: stats.meters)
                    Button("Atur target dan COT") { editingBudget = true }
                }
                Section {
                    Button { select(shape) } label: { Label("Pakai di Rekam", systemImage: "record.circle") }
                    if shape.stops.count >= 2 {
                        Button("Rencanakan ulang titik singgah") { editingStops = true }
                    }
                }
            } else if error == nil { ProgressView() }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
        .navigationTitle(course.name).navigationBarTitleDisplayMode(.inline)
        .task(id: course.geometry) {
            do {
                let data = course.geometry
                let loaded = try await Task.detached { () -> (RouteShape, RouteStats, [TrackSegment]) in
                    let route = try JSONDecoder().decode(RouteShape.self, from: data)
                    return (route, RouteStats(route.samples), route.sections)
                }.value
                guard !Task.isCancelled else { return }
                (shape, stats, sections) = loaded
            } catch { self.error = "Gagal membaca lintasan tersimpan." }
        }
        .sheet(isPresented: $editingBudget) { BudgetEditor(course: course) }
        .sheet(isPresented: $editingStops) {
            if let shape { PlannerView(initial: shape, editing: course) }
        }
    }
    private func select(_ shape: RouteShape) {
        do {
            var plan = journal.plan
            if plan.sport != shape.sport { plan.workout = nil }
            plan.sport = shape.sport
            plan.route = shape
            plan.budget = course.budget
            try journal.configure(plan)
            dismiss()
            nav.tab = .record
        } catch { self.error = error.localizedDescription }
    }
}

struct BudgetSummary: View {
    let budget: EventBudget?
    let meters: Double
    var body: some View {
        if let budget {
            let estimate = budget.estimate(meters: meters)
            let margin = Double(budget.limitMinutes * 60) - estimate
            LabeledContent("Target", value: "\(RideFormat.number(budget.speedKMH)) km/jam")
            LabeledContent("Rencana berhenti", value: "\(budget.stopMinutes) menit")
            LabeledContent("Estimasi finis", value: RideFormat.duration(estimate))
            LabeledContent("Batas finis (COT)", value: RideFormat.duration(Double(budget.limitMinutes * 60)))
            Label("\(margin >= 0 ? "Cadangan" : "Melebihi COT") \(RideFormat.duration(abs(margin)))",
                  systemImage: margin >= 0 ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(margin >= 0 ? Color.green : .orange)
        } else { Text("Target dan batas finis belum diatur.").foregroundStyle(.secondary) }
    }
}

struct BudgetEditor: View {
    let course: SavedCourse
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var speed: String
    @State private var stops: String
    @State private var limit: String
    @State private var error: String?
    init(course: SavedCourse) {
        self.course = course
        _speed = State(initialValue: String(course.speedKMH ?? (course.sportRaw == "run" ? 9 : 20)))
        _stops = State(initialValue: String(course.breakMinutes ?? 10))
        _limit = State(initialValue: String(course.cutoffMinutes ?? 120))
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Anggaran event") {
                    field("Kecepatan (km/jam)", $speed)
                    field("Berhenti (menit)", $stops)
                    field("COT finis (menit)", $limit)
                    Text("COT dihitung sejak mulai, termasuk waktu berhenti.").font(.footnote)
                }
                if let error { Text(error) }
                if course.budget != nil {
                    Button("Hapus target", role: .destructive) { save(nil) }
                }
            }
            .navigationTitle("Target event").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Simpan") { submit() } }
            }
        }
    }
    private func field(_ title: String, _ binding: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: binding).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
    private func submit() {
        guard let kmh = Double(speed.replacingOccurrences(of: ",", with: ".")),
              let stop = Int(stops), let cot = Int(limit) else { error = "Masukkan angka yang valid."; return }
        let value = EventBudget(limitMinutes: cot, stopMinutes: stop, speedKMH: kmh)
        guard value.isValid else { error = "Kecepatan harus 0,1–200 km/jam dan waktu berhenti harus lebih pendek dari COT."; return }
        save(value)
    }
    private func save(_ value: EventBudget?) {
        let old = course.budget
        course.setBudget(value)
        do { try context.save(); dismiss() }
        catch { course.setBudget(old); self.error = "Target gagal disimpan." }
    }
}
