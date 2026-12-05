import SwiftUI

enum MonthChallenge: String, CaseIterable {
    case ride = "Ride 500 km", fondo = "Gran Fondo 100 km", run = "Run 100 km"
    var rule: String {
        switch self {
        case .ride: "Total jarak sepeda bulan ini"
        case .fondo: "Satu ride sejauh 100 km atau lebih"
        case .run: "Total jarak lari bulan ini"
        }
    }
    var target: Double { self == .ride ? 500 : 100 }

    func km(_ rides: [Ride], month: Date) -> Double {
        let c = ActivityInsights.calendar
        let eligible = rides.filter { c.isDate($0.started, equalTo: month, toGranularity: .month) && $0.sport == (self == .run ? .run : .ride) }
        if self == .fondo { return (eligible.map(\.meters).max() ?? 0) / 1000 }
        return eligible.reduce(0) { $0 + $1.meters } / 1000
    }
}

struct MonthlyChallenges: View {
    let rides: [Ride]
    @AppStorage("challenge.joined") private var joined = ""
    @AppStorage("challenge.awards") private var awards = ""
    @State private var awardNotice: String?
    var body: some View {
        VStack(alignment: .leading) {
            Text("Tantangan bulan ini").font(BrandFont.heading)
            ForEach(MonthChallenge.allCases, id: \.self) { item in
                let now = Date.now
                let components = ActivityInsights.calendar.dateComponents([.year,.month], from: now)
                let key = "\(item.rawValue)@\(components.year ?? 0)-\(components.month ?? 0)"
                let km = item.km(rides, month: now)
                let joinedSet = Set(joined.split(separator: "|").map(String.init))
                let subscribed = joinedSet.contains(key)
                let earned = awards.split(separator: "|").contains(Substring(key))
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.rawValue).font(.custom("Outfit-SemiBold", size: 15))
                        Text(item.rule).font(.caption).foregroundStyle(Color.muted)
                    }
                    Spacer()
                    if earned {
                        Label("Tercapai", systemImage: "trophy.fill").font(BrandFont.label)
                    } else {
                        Button(subscribed ? "Keluar" : "Gabung") {
                            var next = joinedSet
                            if subscribed { next.remove(key) } else { next.insert(key) }
                            joined = next.sorted().joined(separator: "|")
                        }.buttonStyle(.bordered)
                    }
                }
                if subscribed || earned {
                    ProgressView(value: min(1, km / item.target))
                    Text("\(RideFormat.number(km)) / \(Int(item.target)) km").font(BrandFont.label)
                }
                Divider()
                    .onChange(of: subscribed && km >= item.target, initial: true) { _, reached in
                        guard reached, !awards.split(separator: "|").contains(Substring(key)) else { return }
                        awards = awards.isEmpty ? key : awards + "|" + key
                        awardNotice = item.rawValue
                    }
            }
        }.strideCard().alert("Penghargaan baru", isPresented: Binding(get: { awardNotice != nil }, set: { if !$0 { awardNotice = nil } })) {
            Button("Tutup") { awardNotice = nil }
        } message: { Text(awardNotice ?? "") }
    }
}
