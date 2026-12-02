import Charts
import SwiftData
import SwiftUI

struct ProgressCard: View {
    let rides: [Ride]
    @State private var range = InsightRange.week
    @State private var metric = InsightMetric.distance
    @State private var cursor: Date?

    var body: some View {
        let from = range.start(on: .now, calendar: ActivityInsights.calendar)
        let series = ActivityInsights.series(rides, from: from, through: .now, daily: range.daily)
        let known = series.compactMap { $0.value(metric) }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Progres").font(BrandFont.heading)
                Spacer()
                Picker("Metrik", selection: $metric) {
                    ForEach(InsightMetric.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Picker("Rentang", selection: $range) {
                ForEach(InsightRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Text(known.count == series.count ? RideFormat.number(known.reduce(0,+), digits: metric == .count ? 0 : 1) + " " + metric.unit : "Total belum diketahui")
                .font(BrandFont.figure)
            Chart(series) { b in
                if let amount = b.value(metric) {
                    BarMark(x: .value("Tanggal", b.day), y: .value(metric.rawValue, amount))
                        .foregroundStyle(Color.signal)
                }
                if let cursor, b.id == nearest(cursor, in: series)?.id {
                    RuleMark(x: .value("Dipilih", b.day)).foregroundStyle(Color.muted)
                }
            }.chartXSelection(value: $cursor).frame(height: 104)
            if let cursor, let b = nearest(cursor, in: series) {
                Text(b.day.formatted(.dateTime.day().month(.abbreviated)) + " · " +
                     (b.value(metric).map { RideFormat.number($0) + " " + metric.unit } ?? "Belum diketahui"))
                    .font(BrandFont.label)
            }
        }
    }
    private func nearest(_ date: Date, in series: [ActivityBucket]) -> ActivityBucket? {
        series.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) }
    }
}

struct InsightCarousel: View {
    let rides: [Ride]
    @Query private var parts: [BikePart]
    @State private var page: String? = "Snapshot"
    @AppStorage("athlete.weeklyKM") private var weeklyGoal = 75
    @State private var month = Date()
    private let pages = ["Snapshot", "Progres", "Sepeda", "Kalender", "Analisis HR", "Streak"]
    private let c = ActivityInsights.calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(pages, id: \.self) { name in
                            Button(name) { page = name }
                                .font(.custom("Outfit-SemiBold", size: 14))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .foregroundStyle(page == name ? Color.white : .muted)
                                .background(page == name ? Color.signal : .panel, in: Capsule())
                                .overlay { Capsule().strokeBorder(Color.outline.opacity(0.6)) }
                                .accessibilityAddTraits(page == name ? .isSelected : []).id(name)
                        }
                    }
                }.scrollIndicators(.hidden)
                .onChange(of: page) { _, selected in if let selected { proxy.scrollTo(selected, anchor: .center) } }
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(pages, id: \.self) { name in
                        VStack(alignment: .leading, spacing: 10) { content(name) }
                            .frame(minHeight: 225, alignment: .topLeading).strideCard().containerRelativeFrame(.horizontal).id(name)
                    }
                }.scrollTargetLayout()
            }.scrollPosition(id: $page).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private func content(_ name: String) -> some View {
        switch name {
        case "Progres": ProgressCard(rides: rides)
        case "Sepeda":
            let cycle = rides.filter { $0.sport == .ride }.map { BikeMileage(start: $0.started, meters: $0.meters) }
            let wear = parts.map { ($0, $0.wear(cycle)) }.sorted { $0.1.fraction > $1.1.fraction }
            Text("Sepeda").font(BrandFont.heading)
            HStack {
                BrandMetric(label: "km ride", value: RideFormat.number(cycle.reduce(0) { $0 + $1.meters } / 1000))
                BrandMetric(label: "lewat jadwal", value: String(wear.filter { $0.1.fraction >= 1 }.count))
            }
            if let first = wear.first { Text("Paling aus · " + first.0.label + " · " + first.1.status) }
            else { Text("Belum ada komponen yang dilacak.").foregroundStyle(Color.muted) }
            NavigationLink("Atur garasi sepeda") { BikeGarageView(rides: cycle) }
        case "Kalender":
            calendarGrid
        case "Analisis HR":
            let start = InsightRange.month.start(on: .now, calendar: c)
            let measured = rides.filter { $0.started >= start && $0.averageHR != nil }
            Text("Analisis HR").font(BrandFont.heading)
            Text("30 hari terakhir").font(BrandFont.label)
            if measured.isEmpty { Text("Belum ada aktivitas dengan sensor detak jantung.").foregroundStyle(Color.muted) }
            else {
                let time = measured.reduce(0) { $0 + $1.moving }
                let weighted = measured.reduce(0) { $0 + ($1.averageHR ?? 0) * $1.moving }
                BrandMetric(label: "HR rata-rata", value: time > 0 ? RideFormat.number(weighted / time, digits: 0) : "—", unit: "bpm")
                Text("\(measured.count) aktivitas")
            }
        case "Streak":
            let weeks = ActivityInsights.streak(rides, weekly: true)
            let days = ActivityInsights.streak(rides, weekly: false)
            Text("Konsistensi").font(BrandFont.heading)
            HStack {
                BrandMetric(label: "minggu beruntun", value: String(weeks.current))
                BrandMetric(label: "terpanjang", value: String(weeks.longest))
            }
            HStack {
                BrandMetric(label: "hari beruntun", value: String(days.current))
                BrandMetric(label: "terpanjang", value: String(days.longest))
            }
        default:
            let start = c.dateInterval(of: .weekOfYear, for: .now)!.start
            let end = c.date(byAdding: .day, value: 6, to: start)!
            let buckets = ActivityInsights.series(rides, from: start, through: end, daily: true)
            let week = rides.filter { c.isDate($0.started, equalTo: start, toGranularity: .weekOfYear) }
            let last = c.date(byAdding: .weekOfYear, value: -1, to: start)!
            let previous = rides.filter { c.isDate($0.started, equalTo: last, toGranularity: .weekOfYear) }
            Text("Minggu ini sejak " + start.formatted(.dateTime.day().month(.abbreviated))).font(BrandFont.label)
            HStack {
                BrandMetric(label: "Jarak", value: RideFormat.number(week.reduce(0) { $0 + $1.meters } / 1000), unit: "km")
                BrandMetric(label: "Waktu", value: RideFormat.duration(week.reduce(0) { $0 + $1.moving }))
            }
            let km = week.reduce(0) { $0 + $1.meters }/1000
            ProgressView(value: min(km,Double(weeklyGoal)), total: Double(weeklyGoal)) {
                Text("Target mingguan · " + RideFormat.number(km) + " / " + String(weeklyGoal) + " km").font(BrandFont.label)
            }
            Text("Minggu lalu · \(RideFormat.km(previous.reduce(0) { $0 + $1.meters })) · \(previous.count) aktivitas").font(BrandFont.label)
            Chart(buckets) { b in
                BarMark(x: .value("Hari", b.day, unit: .day), y: .value("Jarak (km)", b.distance)).foregroundStyle(Color.signal)
            }.frame(height: 90)
        }
    }

    private var calendarGrid: some View {
        let start = c.dateInterval(of: .month, for: month)!.start
        let count = c.range(of: .day, in: .month, for: month)!.count
        let offset = (c.component(.weekday, from: start) + 5) % 7
        let active = Set(rides.filter { c.isDate($0.started, equalTo: month, toGranularity: .month) }.map { c.component(.day, from: $0.started) })
        return VStack(spacing: 8) {
            HStack {
                Button { month = c.date(byAdding: .month, value: -1, to: start)! } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Bulan sebelumnya")
                Spacer()
                Text(month, format: .dateTime.month(.wide).year()).font(BrandFont.heading)
                Spacer()
                Button { month = c.date(byAdding: .month, value: 1, to: start)! } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Bulan berikutnya")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7)) {
                ForEach(["Sn","Sl","Rb","Km","Jm","Sb","Mg"], id: \.self) { Text($0).font(BrandFont.label) }
                ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 22) }
                ForEach(1...count, id: \.self) { day in
                    Text("\(day)").frame(minWidth: 22, minHeight: 22)
                        .background(active.contains(day) ? Color.signal : .clear, in: Circle())
                        .foregroundStyle(active.contains(day) ? Color.white : .brandText)
                        .accessibilityLabel("\(day)" + (active.contains(day) ? ", ada aktivitas" : ""))
                }
            }
        }
    }
}
