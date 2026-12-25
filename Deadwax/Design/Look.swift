import SwiftUI

extension Color {
    static let ink = Color(red: 23 / 255, green: 27 / 255, blue: 38 / 255)
    static let grey = Color(red: 102 / 255, green: 112 / 255, blue: 133 / 255)
    static let light = Color(red: 242 / 255, green: 243 / 255, blue: 245 / 255)
    static let faint = Color(red: 194 / 255, green: 199 / 255, blue: 210 / 255)
    static let track = Color(red: 228 / 255, green: 230 / 255, blue: 235 / 255)
    /// A button on ink that is switched off.
    static let dim = Color(red: 134 / 255, green: 141 / 255, blue: 158 / 255)
    /// Grey text on ink.
    static let mist = Color(red: 180 / 255, green: 186 / 255, blue: 200 / 255)
}

extension Font {
    static func inter(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        let name = switch weight {
        case .bold: "Inter18pt-Bold"
        case .semibold: "Inter18pt-SemiBold"
        case .medium: "Inter18pt-Medium"
        default: "Inter18pt-Regular"
        }
        return .custom(name, size: size, relativeTo: .body)
    }
}

/// The corner from the approved design: a superellipse, so the curve eases into the straight edge.
struct Squircle: InsettableShape {
    var pad: CGFloat = 0
    /// How far the curve keeps from the corner: a circle is 0.45, less is squarer.
    var k: CGFloat = 0.091
    var tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat

    init(_ r: CGFloat) { tl = r; tr = r; br = r; bl = r }
    /// Fully round ends, for a bar of this height.
    init(pill height: CGFloat) { self.init(height / 2); k = 0.4 }
    init(circle side: CGFloat) { self.init(side / 2); k = 0.448 }

    /// Sits just inside the picture above it, so no edge peeks out.
    var smaller: Squircle { inset(by: 0.5) }

    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(tl, tr), .init(br, bl)) }
        set { tl = newValue.first.first; tr = newValue.first.second; br = newValue.second.first; bl = newValue.second.second }
    }

    nonisolated func inset(by amount: CGFloat) -> Squircle { var s = self; s.pad += amount; return s }

    nonisolated func path(in rect: CGRect) -> Path {
        let b = rect.insetBy(dx: pad, dy: pad)
        let most = min(b.width, b.height) / 2
        let (a, c, d, e) = (min(tl, most), min(tr, most), min(br, most), min(bl, most))
        var p = Path()
        p.move(to: CGPoint(x: b.minX + a, y: b.minY))
        p.addLine(to: CGPoint(x: b.maxX - c, y: b.minY))
        p.addCurve(to: CGPoint(x: b.maxX, y: b.minY + c), control1: CGPoint(x: b.maxX - c * k, y: b.minY), control2: CGPoint(x: b.maxX, y: b.minY + c * k))
        p.addLine(to: CGPoint(x: b.maxX, y: b.maxY - d))
        p.addCurve(to: CGPoint(x: b.maxX - d, y: b.maxY), control1: CGPoint(x: b.maxX, y: b.maxY - d * k), control2: CGPoint(x: b.maxX - d * k, y: b.maxY))
        p.addLine(to: CGPoint(x: b.minX + e, y: b.maxY))
        p.addCurve(to: CGPoint(x: b.minX, y: b.maxY - e), control1: CGPoint(x: b.minX + e * k, y: b.maxY), control2: CGPoint(x: b.minX, y: b.maxY - e * k))
        p.addLine(to: CGPoint(x: b.minX, y: b.minY + a))
        p.addCurve(to: CGPoint(x: b.minX + a, y: b.minY), control1: CGPoint(x: b.minX, y: b.minY + a * k), control2: CGPoint(x: b.minX + a * k, y: b.minY))
        p.closeSubpath()
        return p
    }
}

/// Shadows soft enough to be felt more than seen.
enum Lift {
    case big, card, control, thumb, tab, held

    /// Strength, blur, drop.
    var layers: [(Double, CGFloat, CGFloat)] {
        switch self {
        case .big: [(0.04, 1.5, 1), (0.08, 16, 12), (0.06, 32, 32)]
        case .card: [(0.04, 1, 1), (0.06, 12, 8), (0.05, 22, 20)]
        case .control: [(0.04, 1, 1), (0.05, 7, 4)]
        case .thumb: [(0.05, 1, 1), (0.05, 5, 4)]
        case .tab: [(0.04, 1, 0.5), (0.06, 14, 6), (0.05, 28, 14)]
        case .held: [(0.05, 1.5, 1), (0.11, 20, 16)]
        }
    }
}

extension View {
    /// A squircle background that carries its own shadow, so the content above is not blurred twice.
    func plate(_ shape: Squircle, _ color: Color, _ lift: Lift? = nil) -> some View {
        background {
            ZStack {
                if let lift {
                    ForEach(Array(lift.layers.enumerated()), id: \.offset) { _, l in
                        shape.fill(color).shadow(color: .ink.opacity(l.0), radius: l.1, y: l.2)
                    }
                }
                shape.fill(color)
            }
        }
    }
}

struct Icon: View {
    let name: String
    var size: CGFloat = 24
    init(_ name: String, _ size: CGFloat = 24) { self.name = name; self.size = size }
    var body: some View { Image("i-" + name).resizable().frame(width: size, height: size) }
}

/// Dips slightly under the finger.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// An icon with a full 44 point touch area.
struct IconButton: View {
    let icon: String, label: String
    var size: CGFloat = 24
    var buzz: Buzz?
    let action: () -> Void
    init(_ icon: String, _ label: String, size: CGFloat = 24, buzz: Buzz? = .tap, action: @escaping () -> Void) {
        self.icon = icon; self.label = label; self.size = size; self.buzz = buzz; self.action = action
    }
    var body: some View {
        Button { buzz?.play(); action() } label: { Icon(icon, size).frame(width: 44, height: 44) }
            .buttonStyle(Press())
            .accessibilityLabel(label)
    }
}

struct WideButton: View {
    var icon: String?
    let title: String
    var dark = false
    var buzz: Buzz? = .tap
    let action: () -> Void
    var body: some View {
        Button { buzz?.play(); action() } label: {
            HStack(spacing: 9) {
                if let icon { Icon(icon, 22) }
                Text(title).font(.inter(15, .semibold)).lineLimit(1)
            }
            .foregroundStyle(dark ? .white : Color.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .plate(Squircle(21), dark ? .ink : .light, .control)
        }
        .buttonStyle(Press())
    }
}
