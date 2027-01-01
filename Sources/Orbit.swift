import SwiftUI

extension Color {
    static let sky = Color(red: 0.52, green: 0.84, blue: 1)
    static let mist = Color(red: 0.72, green: 0.76, blue: 0.89)
    static let iris = Color(red: 0.32, green: 0.34, blue: 0.89)
}

struct Orbit: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 420, size.height / 270)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            func oval(_ x: CGFloat, _ y: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: -x, y: -y, width: 2*x, height: 2*y))
            }
            context.drawLayer { glow in
                glow.scaleBy(x: 1, y: 0.65)
                glow.fill(oval(205, 205), with: .radialGradient(
                Gradient(colors: [.cyan.opacity(0.8), .blue.opacity(0.3), .iris.opacity(0)]),
                center: .zero, startRadius: 0, endRadius: 205))
            }
            context.rotate(by: .degrees(-18))
            for radius in [156.0, 176, 201] {
                context.stroke(oval(radius, radius * 0.28), with: .color(.sky.opacity(0.38)), lineWidth: 1)
            }
            context.stroke(oval(106, 106), with: .color(.sky.opacity(0.65)),
                           style: StrokeStyle(lineWidth: 1.5, dash: [1, 6]))
            let planet = oval(83, 83)
            context.fill(planet, with: .radialGradient(Gradient(colors: [
                .white, .cyan, .blue, .iris, Color(red: 0.1, green: 0.05, blue: 0.41), .indigo
            ]), center: CGPoint(x: -8, y: -53), startRadius: 0, endRadius: 142))
            context.stroke(planet, with: .color(.sky.opacity(0.8)), lineWidth: 1.5)
            var arc = Path()
            arc.addArc(center: .zero, radius: 176, startAngle: .zero, endAngle: .degrees(180),
                       clockwise: false, transform: .init(scaleX: 1, y: 0.28))
            context.stroke(arc, with: .linearGradient(Gradient(colors: [.blue, .white, .cyan, .iris]),
                          startPoint: CGPoint(x: -176, y: 0), endPoint: CGPoint(x: 176, y: 0)), lineWidth: 2)
            for (x,y,r) in [(-148.0, 26.7, 5.0), (185, -22, 3), (0, -106, 2)] {
                context.drawLayer { layer in
                    layer.translateBy(x: x, y: y)
                    layer.addFilter(.shadow(color: .cyan, radius: 8, x: 0, y: 0))
                    layer.fill(oval(r, r), with: .color(.white))
                }
            }
            context.rotate(by: .degrees(18))
            for x in [-17, 10] {
                context.fill(Path(roundedRect: CGRect(x: x, y: -12, width: 7, height: 19), cornerRadius: 4),
                             with: .color(.white))
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func panel() -> some View {
        self.padding(26)
            .background(.white.opacity(0.045), in: .rect(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.12)))
    }

    func eyebrow() -> some View {
        self.font(.system(size: 11, weight: .bold, design: .monospaced))
            .tracking(1.6).textCase(.uppercase).foregroundStyle(Color.sky)
    }
}
