import Foundation

/// Definitions and work-duration scaling follow the Android WorkoutLibrary.
enum CyclingWorkouts {
    private struct Block {
        let title: String
        let seconds: Int
        let low: Double?
        let high: Double?
        let cadence: String?
        let scales: Bool

        init(_ title: String, _ minutes: Double, _ low: Double?, _ high: Double?, _ cadence: String? = nil, scales: Bool = true) {
            self.title = title
            seconds = Int((minutes * 60).rounded())
            self.low = low
            self.high = high
            self.cadence = cadence
            self.scales = scales
        }
    }
    private struct Session {
        let name: String
        let level: Int
        let blocks: [Block]
        init(_ name: String, _ level: Int, _ blocks: [Block]) { self.name = name; self.level = level; self.blocks = blocks }
    }
    private static func warm(_ minutes: Double = 10) -> Block { Block("Pemanasan", minutes, 0.50, 0.65, scales: false) }
    private static func cool(_ minutes: Double = 10) -> Block { Block("Pendinginan", minutes, 0.40, 0.55, scales: false) }
    private static func rest(_ minutes: Double) -> Block { Block("Pulih", minutes, 0.45, 0.55, scales: false) }
    private static func repeated(_ n: Int, _ block: [Block]) -> [Block] { (0..<n).flatMap { _ in block } }
    private static let sessions: [Session] = [
        Session("Pemulihan aktif", 0, [Block("Santai, kayuh ringan",40,0.40,0.55,"85–95")]),
        Session("Endurance Z2", 0, [warm(),Block("Zona 2 stabil",60,0.56,0.75),cool()]),
        Session("Long ride", 1, [warm(15),Block("Zona 2, makan dan minum teratur",150,0.56,0.75),cool()]),
        Session("Tempo 3x12", 1, [warm()] + repeated(3,[Block("Tempo",12,0.76,0.87),rest(4)]) + [cool()]),
        Session("Sweet spot 2x20", 1, [warm(15)] + repeated(2,[Block("Sweet spot",20,0.88,0.94),rest(5)]) + [cool()]),
        Session("Threshold 3x10", 2, [warm(15)] + repeated(3,[Block("Threshold",10,0.95,1.05),rest(5)]) + [cool()]),
        Session("Over-under", 2, [warm(15)] + repeated(3,repeated(3,[Block("Under",2,0.92,0.96),Block("Over",1,1.05,1.10)]) + [rest(5)]) + [cool()]),
        Session("VO2max 5x4", 2, [warm(15)] + repeated(5,[Block("VO2max",4,1.06,1.20),rest(4)]) + [cool()]),
        Session("Anaerobik 8x30/30", 3, [warm(15)] + repeated(8,[Block("Keras",0.5,1.21,1.50),rest(0.5)]) + [cool()]),
        Session("Sprint 6x15 detik", 1, [warm(15)] + repeated(6,[Block("Sprint penuh",0.25,1.50,2.50,"100–130"),rest(4.75)]) + [cool()]),
        Session("Climbing repeats 4x8", 2, [warm(15)] + repeated(4,[Block("Menanjak",8,0.90,1.00,"60–75"),rest(5)]) + [cool()]),
        Session("Cadence drills", 0, [warm()] + repeated(6,[Block("Cadence tinggi",2,0.60,0.70,"100–115"),rest(2)]) + [cool()]),
        Session("Tes FTP 20 menit", 1, [warm(15),Block("Pembuka 5 menit",5,1.05,1.20),rest(10),Block("Tes 20 menit, rata-rata setinggi mungkin",20,nil,nil,scales: false),cool(15)]),
        Session("Ramp test", 0, [warm(5)] + (0..<20).map { i in
            let pct = 0.45 + Double(i) * 0.06
            return Block("Ramp " + String(i+1),1,pct,pct,scales: false)
        } + [cool()]),
        Session("Endurance + teknik", 0, [warm(),Block("Zona 2 dengan latihan teknik",45,0.56,0.75),cool()]),
        Session("Simulasi lomba", 3, [warm(20)] + repeated(4,[Block("Ritme peloton",15,0.85,0.95),Block("Serangan",1,1.30,1.60),rest(4)]) + [cool()])
    ]
    static func library(level: Int) -> [Workout] {
        let scales = [0.6, 1.0, 1.3, 1.6]
        let selected = min(3,max(0,level))
        return sessions.filter { $0.level <= selected + 1 }.map { session in
            let factor = scales[selected] / scales[session.level]
            let steps = session.blocks.map { b -> WorkoutStep in
                let duration = b.scales ? max(1,Int((Double(b.seconds) * factor / 30).rounded())) * 30 : b.seconds
                return WorkoutStep(label: b.title, minutes: duration / 60, effort: b.low.map { min(10,max(1,Int(($0*7).rounded()))) } ?? 9,
                                   exactSeconds: duration, lowFTP: b.low, highFTP: b.high, cadence: b.cadence)
            }
            return Workout(title: session.name, sport: .ride, steps: steps)
        }
    }
}
