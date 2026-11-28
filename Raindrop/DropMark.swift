import SwiftUI

/// The raindrop of the app icon, drawn the same way: a point at the top, a round body, a highlight.
/// `scripts/make-icon.swift` draws the icon itself; keep the two alike.
struct DropMark: View {
    var body: some View {
        DropShape()
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.72, green: 0.92, blue: 1),
                        Color(red: 0.3, green: 0.72, blue: 1),
                        Color(red: 0.13, green: 0.5, blue: 0.9),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            .overlay {
                GeometryReader { geometry in
                    let size = geometry.size
                    Ellipse()
                        .fill(.white.opacity(0.42))
                        .frame(width: size.width * 0.16, height: size.height * 0.24)
                        .rotationEffect(.degrees(-28))
                        .position(x: size.width * 0.3, y: size.height * 0.56)
                }
            }
            .aspectRatio(316.0 / 468.0, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

/// The outline of the drop, in the proportions of the icon: 316 wide by 468 tall.
struct DropShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        let centre = CGPoint(x: rect.midX, y: rect.maxY - radius)
        let tip = CGPoint(x: rect.midX, y: rect.minY)
        // How far above the body's middle the sides start to lean in, as in the icon.
        let shoulder = radius * 0.76
        var path = Path()
        path.move(to: tip)
        path.addCurve(
            to: CGPoint(x: centre.x + radius, y: centre.y),
            control1: CGPoint(x: rect.midX + radius * 0.18, y: rect.minY + rect.height * 0.21),
            control2: CGPoint(x: centre.x + radius, y: centre.y - shoulder)
        )
        path.addArc(center: centre, radius: radius, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        path.addCurve(
            to: tip,
            control1: CGPoint(x: centre.x - radius, y: centre.y - shoulder),
            control2: CGPoint(x: rect.midX - radius * 0.18, y: rect.minY + rect.height * 0.21)
        )
        path.closeSubpath()
        return path
    }
}

#Preview {
    DropMark().frame(height: 200).padding().background(.black)
}
