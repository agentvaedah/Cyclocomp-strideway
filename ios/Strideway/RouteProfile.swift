import SwiftUI

/// The attached route's height along its distance, thinned for the live recording card.
struct RouteProfile {
    struct Point { let meters: Double; let height: Double; let section: Int }
    /// Every height sample, so a short hill between two drawn points still counts as a climb.
    let points: [Point]
    let drawn: [Point]
    let total: Double
    /// False when some route points lack a height, as with the route's own "Belum diketahui" ascent.
    let complete: Bool

    init?(_ stats: RouteStats) {
        let all = stats.elevation.map { Point(meters: $0.kilometers * 1000, height: $0.height, section: $0.section) }
        let step = max(1, all.count / 400)
        points = all
        drawn = all.enumerated().compactMap { i, p in i % step == 0 || i == all.count - 1 ? p : nil }
        total = stats.meters
        complete = stats.ascent != nil
        guard points.count >= 2, total > 0, let low = points.map(\.height).min(),
              let high = points.map(\.height).max(), high > low else { return nil }
    }

    /// The route from the rider onward, starting at the height interpolated for the rider's own position.
    private func ahead(from meters: Double) -> ArraySlice<Point> {
        guard let next = points.firstIndex(where: { $0.meters >= meters }) else { return [] }
        var rest = points[next...]
        if next > 0, points[next - 1].section == points[next].section, points[next].meters > meters {
            let a = points[next - 1], b = points[next]
            let height = a.height + (b.height - a.height) * (meters - a.meters) / (b.meters - a.meters)
            rest = [Point(meters: meters, height: height, section: b.section)] + rest
        }
        return rest
    }

    /// Climb still ahead, counted with the same estimator as a route's total ascent.
    func remainingGain(from meters: Double) -> Double {
        var counter = ElevationGain(), section: Int?
        for p in ahead(from: meters) {
            // A gap between imported segments is not ridden, so a height jump across it is no climb.
            if p.section != section { counter.resetWindow(); section = p.section }
            counter.add(distance: p.meters, height: p.height)
        }
        return counter.gain
    }

    /// The first stretch ahead that rises at least 3% over 100 m or more within one segment.
    func nextClimb(from meters: Double) -> (grade: Double, away: Double)? {
        let ahead = Array(ahead(from: meters))
        var end = 0
        for (i, start) in ahead.enumerated() {
            end = max(end, i)
            while end + 1 < ahead.count && ahead[end + 1].section == start.section && ahead[end].meters - start.meters < 100 { end += 1 }
            let run = ahead[end].meters - start.meters
            guard run >= 100 else { continue }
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
            let low = profile.drawn.map(\.height).min() ?? 0, high = profile.drawn.map(\.height).max() ?? 1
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
            context.fill(area(profile.drawn), with: .color(.primary.opacity(0.12)))
            if let progress {
                // The fill ends on the profile exactly under the marker, not at the last sample behind it.
                var done = profile.drawn.filter { $0.meters <= progress }
                if let a = done.last, let b = profile.drawn.first(where: { $0.meters > progress }) {
                    let height = a.height + (b.height - a.height) * (progress - a.meters) / (b.meters - a.meters)
                    done.append(.init(meters: progress, height: height, section: a.section))
                }
                context.fill(area(done), with: .color(Color.signal.opacity(0.4)))
            }
            var line = Path()
            line.addLines(profile.drawn.map(spot))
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
