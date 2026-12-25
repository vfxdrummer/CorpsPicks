import SwiftUI

// The palette comes from Mike Krejci's original shield: blue, white and red on field green.
extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    static let night = Color(hex: 0x0B2239)
    static let panel = Color(hex: 0x15334F)
    static let turf = Color(hex: 0x3F9C4C)
    static let turfDark = Color(hex: 0x37904A)
    static let floor = Color(hex: 0x5B3FA6)
    static let floorDark = Color(hex: 0x4C3391)
    static let chalk = Color(hex: 0xF1F1F2)
    static let haze = Color(hex: 0xA9BDCC)
    static let brass = Color(hex: 0xFFC531)
    static let flare = Color(hex: 0xFF7A66)

    static let corpsBlue = Color(hex: 0x1B75BB)
    static let corpsRed = Color(hex: 0xDD3A2A)
    static let leaf = Color(hex: 0x6FD67A)
}

/// A card color with the text color that reads on it. Cards take turns: blue, white, red.
struct Flag {
    let fill: Color
    let ink: Color

    static let blue = Flag(fill: .corpsBlue, ink: .white)
    static let white = Flag(fill: .chalk, ink: .night)
    static let red = Flag(fill: .corpsRed, ink: .white)

    static func turn(_ index: Int) -> Flag { [blue, white, red][index % 3] }
}

extension Font {
    /// The poster lettering used for names, dates and scores. Scales with Dynamic Type.
    static func poster(_ style: Font.TextStyle) -> Font {
        .system(style, design: .default, weight: .black).width(.compressed)
    }
}

/// Help and the privacy policy share one web page.
struct HelpLinks: View {
    private static let page = URL(string: "https://claude.ai/artifact/D3VAspTFu4fa9fMPWEaivN")!
    private static let privacy = URL(string: "https://claude.ai/artifact/D3VAspTFu4fa9fMPWEaivN#privacy")!

    var body: some View {
        HStack(spacing: 24) {
            Link("Help and Contact", destination: Self.page)
            Link("Privacy Policy", destination: Self.privacy)
        }
        .font(.subheadline)
        .underline()
        .frame(minHeight: 44)
    }
}

/// A flag: a rectangle whose trailing edge leans.
struct Silk: Shape {
    var lean: CGFloat = 14

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - lean, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

extension Circuit {
    /// DCI performs on a football field, WGI on a gym floor.
    var surface: Color { self == .wgi ? .floor : .turf }
    var surfaceDark: Color { self == .wgi ? .floorDark : .turfDark }
}

private struct CircuitKey: EnvironmentKey {
    static let defaultValue = Circuit.dci
}

extension EnvironmentValues {
    /// Sets the surface that picks and results are drawn on.
    var circuit: Circuit {
        get { self[CircuitKey.self] }
        set { self[CircuitKey.self] = newValue }
    }
}

/// The performance surface seen from the press box, with a group moving from set to set.
struct DrillField: View {
    var circuit = Circuit.dci
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            Canvas { canvas, size in
                draw(in: &canvas, size: size,
                     time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            }
        }
        .accessibilityHidden(true)
    }

    private func place(_ point: CGPoint, in size: CGSize) -> CGPoint {
        let spread = 0.72 + 0.62 * point.y
        return CGPoint(x: size.width * (0.5 + (point.x - 0.5) * spread),
                       y: size.height * (0.06 + 0.94 * pow(point.y, 1.25)))
    }

    private func drawYardLines(in canvas: inout GraphicsContext, size: CGSize) {
        for yard in 0...12 {
            let x = Double(yard) / 12 * 1.4 - 0.2
            var line = Path()
            line.move(to: place(CGPoint(x: x, y: 0), in: size))
            line.addLine(to: place(CGPoint(x: x, y: 1), in: size))
            canvas.stroke(line, with: .color(.chalk.opacity(0.28)), lineWidth: 1.5)
        }
        for hash in [0.36, 0.68] {
            for mark in 0...48 {
                let x = Double(mark) / 48 * 1.4 - 0.2
                var tick = Path()
                tick.move(to: place(CGPoint(x: x - 0.006, y: hash), in: size))
                tick.addLine(to: place(CGPoint(x: x + 0.006, y: hash), in: size))
                canvas.stroke(tick, with: .color(.chalk.opacity(0.35)), lineWidth: 1.5)
            }
        }
    }

    /// Nested panels, like a painted floor tarp.
    private func drawFloor(in canvas: inout GraphicsContext, size: CGSize) {
        let panels: [(inset: Double, color: Color)] = [
            (0.06, Color(hex: 0x7A55CF)), (0.18, Color(hex: 0xB04FA8)), (0.3, Color(hex: 0xE8668A))
        ]
        for panel in panels {
            let low = panel.inset, high = 1 - panel.inset
            var shape = Path()
            shape.addLines([CGPoint(x: 0.5, y: low), CGPoint(x: high, y: 0.5),
                            CGPoint(x: 0.5, y: high), CGPoint(x: low, y: 0.5)].map { place($0, in: size) })
            shape.closeSubpath()
            canvas.fill(shape, with: .color(panel.color.opacity(0.75)))
        }
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        canvas.fill(Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(Gradient(colors: [circuit.surfaceDark, circuit.surface]),
                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        if circuit == .wgi { drawFloor(in: &canvas, size: size) } else { drawYardLines(in: &canvas, size: size) }
        for (index, point) in Formation.positions(at: time).enumerated() {
            let spot = place(point, in: size)
            let radius = 2.2 + 2.4 * point.y
            let shadow = CGRect(x: spot.x - radius, y: spot.y + radius * 0.5, width: radius * 2, height: radius)
            canvas.fill(Path(ellipseIn: shadow), with: .color(.black.opacity(0.3)))
            let dot = CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)
            canvas.fill(Path(ellipseIn: dot), with: .color([.corpsBlue, .chalk, .corpsRed][index % 3]))
        }
    }
}

/// One stripe of the surface, with hash marks when it's a football field.
struct TurfStripe: View {
    let index: Int
    @Environment(\.circuit) private var circuit

    var body: some View {
        (index.isMultiple(of: 2) ? circuit.surface : circuit.surfaceDark)
            .overlay(alignment: .bottom) { Color.chalk.opacity(0.55).frame(height: 2) }
            .overlay(alignment: .trailing) {
                if circuit == .dci {
                    VStack {
                        ForEach(0..<4, id: \.self) { _ in
                            Spacer()
                            Color.chalk.opacity(0.4).frame(width: 10, height: 2)
                        }
                        Spacer()
                    }
                }
            }
    }
}

struct MedalImage: View {
    let medal: Medal
    var size: CGFloat = 44

    var body: some View {
        Image("medal-\(medal.rawValue)")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("\(medal.rawValue.capitalized) medal")
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.poster(.title2))
            .foregroundStyle(Color.chalk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct DoublePointsTag: View {
    var body: some View {
        Label("Double points", systemImage: "star.fill")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.night)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.brass, in: Capsule())
    }
}

struct Notice: View {
    let message: String
    var systemImage = "exclamationmark.triangle.fill"

    var body: some View {
        Label(message, systemImage: systemImage)
            .foregroundStyle(Color.chalk)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// A quick press-in so cards feel like buttons.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// On iPad, keeps scrolling content in a centered column that's comfortable to read.
private struct ReadableColumn: ViewModifier {
    static let width: CGFloat = 720
    @State private var margin: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margin > 0 ? margin : nil, for: .scrollContent)
            .background {
                GeometryReader { space in
                    Color.clear.onChange(of: space.size.width, initial: true) { _, width in
                        margin = max(0, (width - Self.width) / 2)
                    }
                }
            }
    }
}

extension View {
    func nightBackground() -> some View {
        modifier(ReadableColumn())
            .background(Color.night.ignoresSafeArea())
            .toolbarBackground(Color.night, for: .navigationBar)
            .foregroundStyle(Color.chalk)
    }
}
