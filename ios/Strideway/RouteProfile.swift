import SwiftUI

/// The attached route's height along its distance, thinned for the live recording card.
struct RouteProfile {
    struct Point { let meters: Double; let height: Double }
    let points: [Point]
    let total: Double

    init?(_ stats: RouteStats) {
        let all = stats.elevation, step = max(1, all.count / 400)
        points = all.enumerated().compactMap { i, p in
            i % step == 0 || i == all.count - 1 ? Point(meters: p.kilometers * 1000, height: p.height) : nil
        }
        total = stats.meters
        guard points.count >= 2, total > 0, let low = points.map(\.height).min(),
              let high = points.map(\.height).max(), high > low else { return nil }
    }

    /// Climb still ahead, counted with the same estimator as a route's total ascent.
    func remainingGain(from meters: Double) -> Double {
        var counter = ElevationGain()
        for p in points where p.meters >= meters { counter.add(distance: p.meters, height: p.height) }
        return counter.gain
    }

    /// The first stretch ahead that rises at least 3% over 100 m or more.
    func nextClimb(from meters: Double) -> (grade: Double, away: Double)? {
        let ahead = points.filter { $0.meters >= meters }
        var end = 0
        for (i, start) in ahead.enumerated() {
            end = max(end, i)
            while end + 1 < ahead.count && ahead[end].meters - start.meters < 100 { end += 1 }
            let run = ahead[end].meters - start.meters
            guard run >= 100 else { break }
            let grade = (ahead[end].height - start.height) / run * 100
            if grade >= 3 { return (grade, start.meters - meters) }
        }
        return nil
    }
}

struct ElevationStrip: View {
    let profile: RouteProfile
    let progress: Double?

    var body: some View {
        Canvas { context, size in
            let low = profile.points.map(\.height).min() ?? 0, high = profile.points.map(\.height).max() ?? 1
            func spot(_ p: RouteProfile.Point) -> CGPoint {
                CGPoint(x: p.meters / profile.total * size.width,
                        y: size.height - 2 - (p.height - low) / (high - low) * (size.height - 6))
            }
            func area(_ points: [RouteProfile.Point]) -> Path {
                var path = Path()
                guard let first = points.first, let last = points.last else { return path }
                path.move(to: CGPoint(x: spot(first).x, y: size.height))
                for p in points { path.addLine(to: spot(p)) }
                path.addLine(to: CGPoint(x: spot(last).x, y: size.height))
                path.closeSubpath()
                return path
            }
            context.fill(area(profile.points), with: .color(.primary.opacity(0.12)))
            if let progress {
                context.fill(area(profile.points.filter { $0.meters <= progress }), with: .color(Color.signal.opacity(0.4)))
            }
            var line = Path()
            line.addLines(profile.points.map(spot))
            context.stroke(line, with: .color(.primary), lineWidth: 1.5)
            if let progress {
                let x = min(1, max(0, progress / profile.total)) * size.width
                context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(.signal))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Profil elevasi rute")
        .accessibilityValue(progress.map { "Posisi " + RideFormat.km($0) + " dari " + RideFormat.km(profile.total) } ?? RideFormat.km(profile.total))
    }
}
