import Foundation
import SwiftData

struct WorkoutStep: Codable, Identifiable {
    var id = UUID()
    var label: String
    var minutes: Int
    var effort: Int
    // Optional fields keep previously stored minute-based plans readable.
    var exactSeconds: Int?
    var lowFTP: Double?
    var highFTP: Double?
    var cadence: String?
    var seconds: Int { exactSeconds ?? minutes * 60 }

    func target(ftp: Int) -> String {
        guard let lowFTP, let highFTP else { return "RPE " + String(effort) + "/10" }
        let low = Int((Double(ftp) * lowFTP).rounded())
        let high = Int((Double(ftp) * highFTP).rounded())
        return String(low) + "–" + String(high) + " W" + (cadence.map { " · " + $0 + " rpm" } ?? "")
    }
}

struct Workout: Codable, Identifiable {
    var id = UUID()
    let title: String
    let sport: Sport
    let steps: [WorkoutStep]
    var minutes: Int { (steps.reduce(0) { $0 + $1.seconds } + 59) / 60 }

    func current(at elapsed: Double) -> (step: WorkoutStep, index: Int, remaining: Double)? {
        var end = 0.0
        for (i, step) in steps.enumerated() {
            end += Double(step.seconds)
            if elapsed < end { return (step, i + 1, end - elapsed) }
        }
        return nil
    }

    static func build(kind: Int, sport: Sport, level: Int, progression: Int = 0) -> Workout {
        func step(_ s: String, _ m: Int, _ rpe: Int) -> WorkoutStep { .init(label: s, minutes: m, effort: rpe) }
        let easy = step("Pemanasan", 5 + level * 2, 2)
        let cool = step("Pendinginan", 5, 2)
        switch kind {
        case 1:
            let repetitions = 2 + level + min(2, progression)
            let blocks = (1...repetitions).flatMap { _ in [step("Interval cepat", 2, 7), step("Pemulihan", 2, 2)] }
            return .init(title: "Interval pendek", sport: sport, steps: [easy] + blocks + [cool])
        case 2:
            return .init(title: "Daya tahan", sport: sport,
                         steps: [easy, step("Ritme stabil", 20 + level * 10 + progression * 4, 4), cool])
        case 3:
            return .init(title: "Tempo", sport: sport,
                         steps: [easy, step("Tempo terkontrol", 8 + level * 3 + progression * 2, 6), cool])
        default:
            return .init(title: "Pemulihan aktif", sport: sport, steps: [easy, step("Ringan", 10 + level * 4, 2), cool])
        }
    }
}

struct ScheduledWorkout: Identifiable, Codable {
    let date: Date
    let workout: Workout
    var id: UUID { workout.id }
}

@Model
final class TrainingPlan {
    var goal: String
    var deadline: Date
    var created: Date
    var sessionsData: Data
    init(goal: String, deadline: Date, sessions: [ScheduledWorkout]) throws {
        self.goal = goal
        self.deadline = deadline
        created = .now
        sessionsData = try JSONEncoder().encode(sessions)
    }
    func sessions() throws -> [ScheduledWorkout] { try JSONDecoder().decode([ScheduledWorkout].self, from: sessionsData) }

    static func generate(from start: Date, until end: Date, weekdays: Set<Int>, level: Int,
                         sport: Sport, focus: Int, calendar: Calendar = .current) throws -> [ScheduledWorkout] {
        let first = calendar.startOfDay(for: start), last = calendar.startOfDay(for: end)
        let days = calendar.dateComponents([.day], from: first, to: last).day ?? 0
        guard (1...366).contains(days), !weekdays.isEmpty else {
            throw StrideError("Pilih hari latihan dan tanggal target dalam 1–366 hari ke depan.")
        }
        var result: [ScheduledWorkout] = []
        for d in 0...days {
            guard let date = calendar.date(byAdding: .day, value: d, to: first),
                  weekdays.contains(calendar.component(.weekday, from: date)) else { continue }
            let taper = days >= 14 && days - d < 5
            let cycle = focus == 1 ? [1, 0, 3, 2] : [2, 0, 1, 2]
            let kind = taper || d / 7 % 4 == 3 ? 0 : cycle[result.count % cycle.count]
            let workout = Workout.build(kind: kind, sport: sport, level: level, progression: (d / 7) % 4)
            result.append(.init(date: date, workout: workout))
        }
        guard !result.isEmpty else { throw StrideError("Tidak ada hari terpilih sebelum target.") }
        return result
    }
}
