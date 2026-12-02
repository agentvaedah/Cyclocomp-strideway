import Foundation

enum InsightRange: String, CaseIterable {
    case week = "7H", month = "1B", quarter = "3B", half = "6B", ytd = "YTD", year = "1T"
    var daily: Bool { self == .week || self == .month }

    func start(on today: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: today)
        if self == .week { return calendar.date(byAdding: .day, value: -6, to: day)! }
        if self == .ytd { return calendar.dateInterval(of: .year, for: day)!.start }
        let months = self == .year ? 12 : self == .half ? 6 : self == .quarter ? 3 : 1
        return calendar.date(byAdding: .day, value: 1, to: calendar.date(byAdding: .month, value: -months, to: day)!)!
    }
}

enum InsightMetric: String, CaseIterable {
    case distance = "Jarak", ascent = "Elevasi", time = "Waktu", count = "Aktivitas"
    var unit: String {
        switch self { case .distance: "km"; case .ascent: "m"; case .time: "jam"; case .count: "" }
    }
}

struct ActivityBucket: Identifiable {
    let day: Date
    var id: Date { day }
    var distance = 0.0, ascent = 0.0, moving = 0.0, count = 0
    var missingAscent = false

    mutating func add(_ ride: Ride) {
        distance += ride.meters / 1000
        if let gain = ride.ascentMeters { ascent += gain } else { missingAscent = true }
        moving += ride.moving / 3600
        count += 1
    }

    func value(_ metric: InsightMetric) -> Double? {
        switch metric {
        case .distance: distance
        case .ascent: missingAscent ? nil : ascent
        case .time: moving
        case .count: Double(count)
        }
    }
}

enum ActivityInsights {
    static var calendar: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = .current
        return c
    }

    static func series(_ rides: [Ride], from: Date, through today: Date, daily: Bool, calendar c: Calendar = calendar) -> [ActivityBucket] {
        let end = c.startOfDay(for: today)
        let unit: Calendar.Component = daily ? .day : .weekOfYear
        func key(_ date: Date) -> Date { c.dateInterval(of: unit, for: date)!.start }
        var buckets: [Date: ActivityBucket] = [:]
        var d = key(from)
        while d <= end {
            buckets[d] = ActivityBucket(day: d)
            d = c.date(byAdding: unit, value: 1, to: d)!
        }
        for ride in rides where ride.started >= from && c.startOfDay(for: ride.started) <= end {
            buckets[key(ride.started)]?.add(ride)
        }
        return buckets.values.sorted { $0.day < $1.day }
    }

    static func streak(_ rides: [Ride], weekly: Bool, today: Date = .now, calendar c: Calendar = calendar) -> (current: Int, longest: Int) {
        let unit: Calendar.Component = weekly ? .weekOfYear : .day
        func key(_ date: Date) -> Date { c.dateInterval(of: unit, for: date)!.start }
        let dates = Set(rides.filter { $0.started <= today }.map { key($0.started) }).sorted()
        var last: Date?, run = 0, longest = 0
        for date in dates {
            let previous = c.date(byAdding: unit, value: -1, to: date)
            run = last == previous ? run + 1 : 1
            longest = max(longest, run)
            last = date
        }
        let end = key(today)
        return (last == end || last == c.date(byAdding: unit, value: -1, to: end) ? run : 0, longest)
    }

    static func trimp(_ seconds: Double, averageHR: Double?, rest: Int, maxHR: Int, female: Bool) -> Double {
        guard maxHR > rest, seconds > 0 else { return 0 }
        let ratio = averageHR.map { max(0, min(1, ($0 - Double(rest)) / Double(maxHR - rest))) } ?? 0.6
        return (seconds / 60) * ratio * (female ? 0.86 * exp(1.67 * ratio) : 0.64 * exp(1.92 * ratio))
    }

    struct FitnessDay: Identifiable {
        let day: Date
        var id: Date { day }
        let fitness, fatigue, load: Double
        var form: Double { fitness - fatigue }
    }

    static func fitness(_ rides: [Ride], today: Date = .now, rest: Int, maxHR: Int, female: Bool) -> [FitnessDay] {
        let c = calendar, end = c.startOfDay(for: today)
        let first = c.date(byAdding: .day, value: -41, to: end)!
        let eligible = rides.filter { c.startOfDay(for: $0.started) <= end }
        let loads = Dictionary(grouping: eligible, by: { c.startOfDay(for: $0.started) }).mapValues { group in
            group.reduce(0) { $0 + trimp($1.moving, averageHR: $1.averageHR, rest: rest, maxHR: maxHR, female: female) }
        }
        // Skip long gaps analytically. Daily decay before the 42-day window is the same recurrence.
        var fitness = 0.0, fatigue = 0.0
        var previous: Date?
        for day in loads.keys.filter({ $0 < first }).sorted() {
            let gap = previous.map { c.dateComponents([.day], from: $0, to: day).day ?? 0 } ?? 0
            fitness = fitness * pow(41.0/42, Double(gap)) + loads[day]! / 42
            fatigue = fatigue * pow(6.0/7, Double(gap)) + loads[day]! / 7
            previous = day
        }
        if let previous {
            let gap = max(0, (c.dateComponents([.day], from: previous, to: first).day ?? 1) - 1)
            fitness *= pow(41.0/42, Double(gap))
            fatigue *= pow(6.0/7, Double(gap))
        }
        return (0..<42).map { i in
            let day = c.date(byAdding: .day, value: i, to: first)!
            let load = loads[day] ?? 0
            fitness += (load - fitness) / 42
            fatigue += (load - fatigue) / 7
            return .init(day: day, fitness: fitness, fatigue: fatigue, load: load)
        }
    }
}
