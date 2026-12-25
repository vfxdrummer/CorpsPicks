import SwiftUI

/// The opening: performers march in and form the shield, it lands, then three flags sweep the app into view.
struct SplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var hasLanded = false

    /// Seconds from the start.
    private enum Cue {
        static let land = 0.85
        static let title = 1.0
        static let sweep = 1.75
        static let end = 2.55
        /// How long the still version stays up when Reduce Motion is on.
        static let still = 1.0
    }

    var body: some View {
        GeometryReader { proxy in
            let shield = min(proxy.size.width * 0.62, 320)
            if reduceMotion {
                still(shield)
            } else {
                TimelineView(.animation) { context in
                    let time = start.map { context.date.timeIntervalSince($0) } ?? 0
                    ZStack {
                        // Once the flags cover the screen, the app is behind them.
                        if time < (Cue.sweep + Cue.end) / 2 { scene(time, shield) }
                        Canvas { canvas, size in drawFlags(in: canvas, size: size, time: time) }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: onFinish)
        .accessibilityElement()
        .accessibilityLabel("Corps Picks")
        .accessibilityAction(.default, onFinish)
        .sensoryFeedback(.impact(weight: .heavy), trigger: hasLanded)
        .task {
            start = .now
            if reduceMotion {
                try? await Task.sleep(for: .seconds(Cue.still))
            } else {
                try? await Task.sleep(for: .seconds(Cue.land))
                hasLanded = true
                try? await Task.sleep(for: .seconds(Cue.end - Cue.land))
            }
            if !Task.isCancelled { onFinish() }
        }
    }

    private func still(_ shield: CGFloat) -> some View {
        ZStack {
            Color.night
            Image("logo").resizable().scaledToFit().frame(width: shield, height: shield)
            title.offset(y: shield * 0.68)
        }
    }

    private var title: some View {
        Text("CORPS PICKS")
            .font(.system(size: 64, weight: .black).width(.compressed))
            .foregroundStyle(Color.chalk)
            .fixedSize()
    }

    private func scene(_ time: Double, _ shield: CGFloat) -> some View {
        let landed = time - Cue.land
        let titleTime = time - Cue.title
        // Drops in from close up, then rings slightly.
        let scale = 1 + 0.9 * (1 - easeOut(landed / 0.16)) + 0.05 * exp(-max(0, landed) * 7) * sin(max(0, landed) * 30)
        return ZStack {
            Color.night
            RadialGradient(colors: [.corpsBlue.opacity(0.55), .clear], center: .center,
                           startRadius: 0, endRadius: shield * 1.2)
                .opacity(min(1, max(0, time / 0.4)))
            Canvas { canvas, size in drawPerformers(in: canvas, size: size, time: time, shield: shield) }
            Image("logo")
                .resizable()
                .scaledToFit()
                .frame(width: shield, height: shield)
                .scaleEffect(scale)
                .opacity(min(1, max(0, landed / 0.06)))
            title
                .scaleEffect(1 + 0.5 * (1 - easeOut(titleTime / 0.2)))
                .opacity(min(1, max(0, titleTime / 0.1)))
                .offset(y: shield * 0.68)
            Color.white.opacity(landed < 0 ? 0 : max(0, 0.5 * (1 - landed / 0.3)))
        }
    }

    // MARK: Drawing

    private func drawPerformers(in canvas: GraphicsContext, size: CGSize, time: Double, shield: CGFloat) {
        let landed = time - Cue.land
        let opacity = landed < 0 ? 1 : max(0, 1 - landed / 0.8)
        guard opacity > 0 else { return }
        let origin = CGPoint(x: size.width / 2 - shield / 2, y: size.height / 2 - shield / 2)
        let radius = shield * 0.021

        for (index, spot) in Self.shieldSpots.enumerated() {
            let entry = Self.entrances[index]
            let from = CGPoint(x: entry.x * size.width, y: entry.y * size.height)
            var point = CGPoint(x: origin.x + spot.x * shield, y: origin.y + spot.y * shield)
            if landed < 0 {
                let progress = ease((time - Double(index % 12) * 0.015) / (Cue.land - 0.2))
                point.x = from.x + (point.x - from.x) * progress
                point.y = from.y + (point.y - from.y) * progress
            } else {
                // The landing knocks everyone outward.
                let push = easeOut(landed / 0.8) * 1.4 * shield
                point.x += (spot.x - 0.5) * push
                point.y += (spot.y - 0.5) * push
            }
            let dot = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            canvas.fill(Path(ellipseIn: dot), with: .color(Flag.turn(index).fill.opacity(opacity)))
        }
    }

    private func drawFlags(in canvas: GraphicsContext, size: CGSize, time: Double) {
        let progress = (time - Cue.sweep) / (Cue.end - Cue.sweep)
        guard (0...1).contains(progress) else { return }
        let lean = size.height * 0.2
        // Three flags together are wider than the screen, so they hide it completely halfway through.
        let width = (size.width + lean) * 0.45
        let left = -(width * 3 + lean) + progress * (width * 3 + lean + size.width + lean)

        for (index, color) in [Color.corpsRed, .chalk, .corpsBlue].enumerated() {
            let x = left + CGFloat(index) * width
            var flag = Path()
            flag.move(to: CGPoint(x: x + lean, y: 0))
            flag.addLine(to: CGPoint(x: x + lean + width + 1, y: 0))
            flag.addLine(to: CGPoint(x: x + width + 1, y: size.height))
            flag.addLine(to: CGPoint(x: x, y: size.height))
            flag.closeSubpath()
            canvas.fill(flag, with: .color(color))
        }
    }

    private func ease(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    private func easeOut(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }

    // MARK: Positions

    /// Evenly spaced around the edge of the shield, 0...1 in both directions.
    private static let shieldSpots: [CGPoint] = {
        var outline = Path()
        outline.move(to: CGPoint(x: 500, y: 14))
        outline.addLine(to: CGPoint(x: 888, y: 112))
        outline.addQuadCurve(to: CGPoint(x: 915, y: 144), control: CGPoint(x: 912, y: 118))
        outline.addLine(to: CGPoint(x: 962, y: 560))
        outline.addQuadCurve(to: CGPoint(x: 948, y: 616), control: CGPoint(x: 965, y: 590))
        outline.addQuadCurve(to: CGPoint(x: 526, y: 982), control: CGPoint(x: 800, y: 850))
        outline.addQuadCurve(to: CGPoint(x: 474, y: 982), control: CGPoint(x: 500, y: 994))
        outline.addQuadCurve(to: CGPoint(x: 52, y: 616), control: CGPoint(x: 200, y: 850))
        outline.addQuadCurve(to: CGPoint(x: 38, y: 560), control: CGPoint(x: 35, y: 590))
        outline.addLine(to: CGPoint(x: 85, y: 144))
        outline.addQuadCurve(to: CGPoint(x: 112, y: 112), control: CGPoint(x: 88, y: 118))
        outline.closeSubpath()
        return (0..<Formation.performers).map { index in
            let end = (Double(index) + 0.5) / Double(Formation.performers)
            let point = outline.trimmedPath(from: 0, to: end).currentPoint ?? .zero
            return CGPoint(x: point.x / 1000, y: point.y / 1000)
        }
    }()

    /// Where each performer enters from: above or below the screen, scattered across it.
    private static let entrances: [CGPoint] = (0..<Formation.performers).map { index in
        let across = (Double(index) * 0.618).truncatingRemainder(dividingBy: 1)
        let depth = (Double(index) * 0.377).truncatingRemainder(dividingBy: 1) * 0.35
        return CGPoint(x: across * 1.4 - 0.2, y: index.isMultiple(of: 2) ? -0.05 - depth : 1.05 + depth)
    }
}
