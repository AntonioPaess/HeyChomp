import SwiftUI

enum BotTrait: String, Codable, CaseIterable, Sendable { case glasses, headphones, cap, sprout, tie, pencil }

/// Rosto de um bot criado pela pessoa.
struct BotFace: View {
    var color: UInt32
    var trait: BotTrait
    var size: CGFloat = 40
    /// Para onde ele olha, de -1 a 1. O widget muda isto a cada passo.
    var gaze = CGSize.zero
    var isHappy = false


    private var tint: Color { Color(hex: color) }

    var body: some View {
        ZStack(alignment: .bottom) {
            UnevenRoundedRectangle(topLeadingRadius: size * 0.4, bottomLeadingRadius: size * 0.26, bottomTrailingRadius: size * 0.26, topTrailingRadius: size * 0.4, style: .continuous)
                .fill(Color(hex: 0x2A2A2E))
                .strokeBorder(tint, lineWidth: max(1.5, size / 40))
                .frame(width: size * 0.84, height: size * 0.72)
            HStack(spacing: size * 0.12) { eye; eye }.offset(x: gaze.width * size * (trait == .glasses ? 0.015 : 0.05), y: gaze.height * size * (trait == .glasses ? 0.01 : 0.03)).padding(.bottom, size * 0.3)
            Canvas { context, area in draw(in: &context, side: area.width) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var eye: some View { Ellipse().fill(Color(hex: 0xF2EBDD)).frame(width: size * 0.1, height: size * (isHappy ? 0.05 : 0.15)).frame(height: size * 0.15) }

    private func draw(in context: inout GraphicsContext, side: CGFloat) {
        let u = side / 100
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * u, y: y * u, width: w * u, height: h * u) }
        let ink = GraphicsContext.Shading.color(tint)
        switch trait {
        case .glasses:
            var path = Path()
            path.addEllipse(in: rect(26, 53, 20, 20)); path.addEllipse(in: rect(54, 53, 20, 20))
            path.move(to: point(46, 63)); path.addLine(to: point(54, 63))
            context.stroke(path, with: ink, lineWidth: 3.5 * u)
        case .headphones:
            var band = Path(); band.addArc(center: point(50, 58), radius: 36 * u, startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
            context.stroke(band, with: ink, lineWidth: 6 * u)
            context.fill(Path(roundedRect: rect(6, 50, 14, 24), cornerRadius: 6 * u), with: ink)
            context.fill(Path(roundedRect: rect(80, 50, 14, 24), cornerRadius: 6 * u), with: ink)
        case .cap:
            var path = Path(); path.move(to: point(22, 38)); path.addQuadCurve(to: point(50, 14), control: point(22, 14)); path.addQuadCurve(to: point(78, 38), control: point(78, 14)); path.closeSubpath()
            context.fill(path, with: ink)
            context.fill(Path(roundedRect: rect(48, 34, 44, 6), cornerRadius: 3 * u), with: ink)
        case .sprout:
            var stem = Path(); stem.move(to: point(50, 32)); stem.addLine(to: point(50, 18)); context.stroke(stem, with: ink, lineWidth: 3 * u)
            var leaves = Path()
            leaves.move(to: point(50, 20)); leaves.addQuadCurve(to: point(32, 5), control: point(33, 20)); leaves.addQuadCurve(to: point(50, 20), control: point(50, 5))
            leaves.move(to: point(50, 23)); leaves.addQuadCurve(to: point(67, 9), control: point(66, 23)); leaves.addQuadCurve(to: point(50, 23), control: point(50, 9))
            context.fill(leaves, with: ink)
        case .tie:
            var path = Path(); path.move(to: point(45, 76)); path.addLines([point(55, 76), point(53, 82), point(57, 96), point(50, 100), point(43, 96), point(47, 82)]); path.closeSubpath()
            context.fill(path, with: ink)
        case .pencil:
            var path = Path(); path.move(to: point(66, 94)); path.addLines([point(70, 83), point(90, 63), point(97, 70), point(77, 90)]); path.closeSubpath()
            context.fill(path, with: ink)
        }
    }
}
