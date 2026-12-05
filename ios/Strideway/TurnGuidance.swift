import CoreLocation

struct RouteTurn: Codable {
    let index: Int
    let words: String

    init?(hint: [Int], count: Int) {
        guard hint.count >= 2, (0..<count).contains(hint[0]) else { return nil }
        let phrase: String
        switch hint[1] {
        case 2: phrase = "Belok kiri"; case 3: phrase = "Serong kiri"; case 4: phrase = "Belok tajam ke kiri"
        case 5: phrase = "Belok kanan"; case 6: phrase = "Serong kanan"; case 7: phrase = "Belok tajam ke kanan"
        case 8,17: phrase = "Tetap di kiri"; case 9,18: phrase = "Tetap di kanan"
        case 10,11,15: phrase = "Putar balik"
        case 13,14: phrase = "Masuk bundaran" + (hint.count > 2 && hint[2] != 0 ? ", ambil keluar ke-" + String(hint[2].magnitude) : "")
        default: return nil
        }
        index = hint[0]; words = phrase
    }
    init(index: Int, words: String) { self.index = index; self.words = words }
}

struct TurnGuidance {
    struct Cue {
        let position: Double; let words: String
        var symbol: String {
            if words.contains("Putar") { return "arrow.uturn.left" }
            if words.contains("bundaran") { return "arrow.triangle.2.circlepath" }
            let left = words.contains("kiri")
            if words.hasPrefix("Belok") { return left ? "arrow.turn.up.left" : "arrow.turn.up.right" }
            return left ? "arrow.up.left" : "arrow.up.right"
        }
    }
    let cues: [Cue]
    private var warnedAt: Date?
    var offRoute: Bool { warnedAt != nil }
    private var farSince: Date?
    private var spoken = Set<String>()

    init(_ shape: RouteShape) {
        let points = shape.samples, distances = RouteStats(points).cumulative
        let turns = shape.turns?.isEmpty == false ? shape.turns! : Self.infer(points, distances: distances)
        cues = turns.filter { points.indices.contains($0.index) }.sorted { $0.index < $1.index }.map { Cue(position: distances[$0.index], words: $0.words) }
    }
    private static func infer(_ p: [GeoSample], distances d: [Double]) -> [RouteTurn] {
        func bearing(_ a: GeoSample, _ b: GeoSample) -> Double {
            let r = Double.pi/180, dl = (b.longitude - a.longitude)*r
            let x = cos(a.latitude*r)*sin(b.latitude*r) - sin(a.latitude*r)*cos(b.latitude*r)*cos(dl)
            return atan2(sin(dl)*cos(b.latitude*r),x)/r
        }
        var turns: [(Int,Double)] = []
        guard p.count >= 3 else { return [] }
        var left = 0, right = 2
        for i in 1..<(p.count-1) {
            guard p[i-1].segment == p[i].segment, p[i+1].segment == p[i].segment else { left = i; continue }
            while left+1 < i && d[i] - d[left+1] >= 20 { left += 1 }
            right = max(i+1,right)
            while right < p.count-1 && p[right+1].segment == p[i].segment && d[right]-d[i] < 20 { right += 1 }
            let delta = (bearing(p[i],p[right])-bearing(p[left],p[i])+540).truncatingRemainder(dividingBy: 360)-180
            guard abs(delta) >= 25 else { continue }
            if let last = turns.last, p[last.0].segment == p[i].segment && d[i]-d[last.0] <= 30 {
                if abs(delta) > abs(last.1) { turns[turns.count-1] = (i,delta) }
            } else { turns.append((i,delta)) }
        }
        return turns.map { i,delta in
            let direction = delta < 0 ? " kiri" : " kanan"
            let action = abs(delta) >= 120 ? "Belok tajam ke" : abs(delta) >= 50 ? "Belok" : "Serong"
            return RouteTurn(index: i, words: abs(delta) >= 160 ? "Putar balik" : action + direction)
        }
    }
    func needsNewRoute(at time: Date) -> Bool {
        warnedAt.map { time.timeIntervalSince($0) >= 10 } == true
    }

    mutating func resetFix() { farSince = nil; warnedAt = nil }
    func upcoming(at progress: Double) -> [Cue] {
        guard let first = next(at: progress), let i = cues.firstIndex(where: { $0.position == first.position }) else { return [] }
        return Array(cues[i...].prefix(2))
    }
    func next(at progress: Double) -> Cue? {
        var lower = 0, upper = cues.count
        while lower < upper {
            let mid = lower + (upper-lower)/2
            if cues[mid].position < progress-1 { lower = mid+1 } else { upper = mid }
        }
        return lower < cues.count ? cues[lower] : nil
    }
    mutating func update(along: Double, away: Double, at time: Date) -> String? {
        if away > 50 {
            if farSince == nil { farSince = time }
            if !offRoute, let since = farSince, time.timeIntervalSince(since) >= 5 {
                warnedAt = time; return "Keluar rute."
            }
        } else {
            farSince = nil
            if offRoute && away < 30 { warnedAt = nil; return "Kembali di rute." }
        }
        guard !offRoute, let cue = next(at: along), cue.position-along <= 200 else { return nil }
        let now = cue.position-along <= 30
        let key = String(cue.position) + (now ? "now" : "prepare")
        guard spoken.insert(key).inserted else { return nil }
        return now ? cue.words + " sekarang" : cue.words + " dalam " + String(Int((cue.position-along).rounded())) + " meter"
    }
}
