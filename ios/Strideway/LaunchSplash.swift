import SwiftUI

private struct LaunchScene {
    private struct Coordinates: Decodable {
        let route: [CGFloat]
        let heading: [Double]
        let major, minor: [[CGFloat]]
    }

    static let shared: LaunchScene? = try? LaunchScene()
    let route: Path
    let minor, major: Path
    let points: [CGPoint]
    let heading: [Double]

    private init() throws {
        guard let url = Bundle.main.url(forResource: "LaunchContours", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let file = try JSONDecoder().decode(Coordinates.self, from: Data(contentsOf: url))
        points = Self.coordinates(file.route)
        guard points.count > 1, points.count == file.heading.count else { throw CocoaError(.fileReadCorruptFile) }
        heading = file.heading
        var line = Path()
        line.addLines(points)
        route = line
        minor = Self.contours(file.minor)
        major = Self.contours(file.major)
    }

    private static func coordinates(_ values: [CGFloat]) -> [CGPoint] {
        stride(from: 0, to: values.count - 1, by: 2).map { CGPoint(x: values[$0], y: values[$0 + 1]) }
    }

    private static func contours(_ lines: [[CGFloat]]) -> Path {
        Path { path in
            for values in lines {
                let pts = coordinates(values)
                guard let first = pts.first, let last = pts.last, pts.count >= 2 else { continue }
                path.move(to: first)
                for (a, b) in zip(pts.dropFirst(), pts.dropFirst(2)) {
                    path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
                }
                path.addLine(to: last)
            }
        }
    }
}

struct LaunchSplash: View {
    let dismiss: () -> Void
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { frame in
            let t = frame.date.timeIntervalSince(start)
            Canvas { context, size in
                let width = size.width
                let height = size.height
                let anchor = CGPoint(x: width / 2, y: height * (0.5 + 0.08 * ease(phase(t, 0.4, 1.6))))
                if t < 3.2, let scene = LaunchScene.shared {
                    drawMap(scene, context: context, size: size, anchor: anchor, time: t)
                }
                let fontSize = width * 0.18
                let font = Font.custom("StridewaySans-BoldItalic", fixedSize: fontSize)
                let word = "Strıdeway"
                let rendered = context.resolve(Text(word).font(font).foregroundStyle(Color.brandText))
                let bounds = rendered.measure(in: size)
                let left = (width - bounds.width) / 2
                let right = width - left
                let base = height * 0.485
                let lineY = base + 0.337 * fontSize
                let reveal = ease(phase(t, 3.2, 3.9))
                let edge = left + bounds.width * reveal
                let dotTarget = CGPoint(x: left + context.resolve(Text("Str").font(font)).measure(in: size).width + fontSize * 0.24,
                                        y: base - fontSize * 0.69)
                if t > 3.2 {
                    var letters = context
                    letters.clip(to: Path(CGRect(x: left - 4, y: 0, width: (bounds.width + 8) * reveal, height: height)))
                    let origin = CGPoint(x: left, y: base - rendered.firstBaseline(in: size))
                    letters.draw(rendered, at: origin, anchor: .topLeading)
                    let from = left + bounds.width * ease(phase(t, 4.05, 4.6))
                    if from < edge {
                        var underline = Path()
                        underline.move(to: CGPoint(x: from, y: lineY))
                        underline.addLine(to: CGPoint(x: edge, y: lineY))
                        context.stroke(underline, with: .color(.signal), lineWidth: 3)
                    }
                    let tagline = Text("Rekam jalurmu. Baca medannya.").font(.custom("Outfit-Regular", fixedSize: fontSize * 0.242))
                        .foregroundStyle(Color.muted.opacity(phase(t, 4.25, 4.65)))
                    context.draw(tagline, at: CGPoint(x: width / 2, y: base + 0.84 * fontSize), anchor: .bottom)
                }
                var dot = anchor
                if t >= 3.9 {
                    let hop = phase(t, 3.9, 4.35)
                    let mix = (1 - cos(.pi * hop)) / 2
                    dot = CGPoint(x: right + (dotTarget.x - right) * mix,
                                  y: lineY + (dotTarget.y - lineY) * mix - 4 * hop * (1-hop) * width * 0.3)
                } else if t >= 3.2 {
                    dot = CGPoint(x: edge, y: lineY)
                } else if t >= 2.7 {
                    let mix = ease(phase(t, 2.7, 3.2))
                    dot = CGPoint(x: anchor.x + (left - anchor.x) * mix * mix,
                                  y: anchor.y + (lineY - anchor.y) * mix + 2 * fontSize * mix * (1-mix))
                }
                for ping in [0.1, 0.3] {
                    let u = phase(t, ping, ping + 1.2)
                    if u > 0 && u < 1 {
                        let r = width * 0.52 * (1 - pow(1-u, 3))
                        context.stroke(Path(ellipseIn: rect(anchor, radius: r)), with: .color(.signal.opacity(0.7 * (1-u))), lineWidth: 1.5)
                    }
                }
                let r = 8 + (fontSize * 0.078 - 8) * phase(t, 3.9, 4.35)
                context.fill(Path(ellipseIn: rect(dot, radius: r)), with: .color(.signal))
            }
            .background(Color.ink)
            .opacity(1 - phase(t, 4.75, 5))
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Strideway")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text("Lewati"), dismiss)
        .task {
            do { try await Task.sleep(for: .seconds(5)); dismiss() } catch {}
        }
    }

    private func drawMap(_ scene: LaunchScene, context: GraphicsContext, size: CGSize, anchor: CGPoint, time: Double) {
        let progress = (1 - cos(.pi * phase(time, 0.5, 2.7))) / 2
        let cursor = progress * Double(scene.points.count - 1)
        let i = min(Int(cursor), scene.points.count - 2)
        let u = cursor - Double(i)
        let a = scene.points[i], b = scene.points[i + 1]
        let scale = size.width / 1080 * (1.05 + 0.1 * (1 - pow(1 - phase(time, 0, 2), 3)))
        var world = context
        world.opacity = 1 - ease(phase(time, 2.7, 3.2))
        let radius = hypot(size.width, size.height) * (1 - pow(1 - phase(time, 0.15, 1.4), 3))
        world.clip(to: Path(ellipseIn: rect(anchor, radius: radius)))
        world.translateBy(x: anchor.x, y: anchor.y)
        world.rotate(by: .radians(-Double.pi / 2 - scene.heading[i] - u * (scene.heading[i + 1] - scene.heading[i])))
        world.scaleBy(x: scale, y: scale)
        world.translateBy(x: -(a.x + u * (b.x - a.x)), y: -(a.y + u * (b.y - a.y)))
        world.stroke(scene.minor, with: .color(.muted.opacity(0.24)), lineWidth: 0.6 / scale)
        world.stroke(scene.major, with: .color(.muted.opacity(0.50)), lineWidth: 0.9 / scale)
        world.stroke(scene.route, with: .color(.brandText.opacity(0.28)), style: StrokeStyle(lineWidth: 1 / scale, dash: [6 / scale, 7 / scale]))
        world.stroke(scene.route.trimmedPath(from: 0, to: progress), with: .color(.signal), lineWidth: 3 / scale)
    }

    private func phase(_ t: Double, _ start: Double, _ end: Double) -> Double { min(1, max(0, (t - start) / (end - start))) }
    private func ease(_ u: Double) -> Double { u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2 }
    private func rect(_ center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }
}
