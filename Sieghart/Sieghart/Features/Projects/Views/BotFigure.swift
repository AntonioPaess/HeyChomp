import SwiftUI

extension BotLook.Paint {
    var light: Color {
        switch self {
        case .blue: Color(red: 0.36, green: 0.69, blue: 0.98)
        case .coral: Color(red: 0.98, green: 0.52, blue: 0.38)
        case .gold: Color(red: 0.98, green: 0.78, blue: 0.29)
        case .pink: Color(red: 0.95, green: 0.50, blue: 0.68)
        case .teal: Color(red: 0.31, green: 0.80, blue: 0.76)
        }
    }
    var shade: Color {
        switch self {
        case .blue: Color(red: 0.12, green: 0.40, blue: 0.74)
        case .coral: Color(red: 0.72, green: 0.26, blue: 0.16)
        case .gold: Color(red: 0.76, green: 0.50, blue: 0.08)
        case .pink: Color(red: 0.70, green: 0.24, blue: 0.44)
        case .teal: Color(red: 0.08, green: 0.50, blue: 0.48)
        }
    }
}

/// Um bot da família: o corpo e os olhos aprovados do Chomp, com o traço e a cor dele.
/// Pisca, olha para o lado enquanto trabalha e olha para quem passa o mouse.
struct BotFigure: View {
    enum Mood: Equatable { case calm, working, asking, happy }
    let look: BotLook
    var size: CGFloat = 96
    var mood = Mood.calm
    var animates = true
    var gaze = CGSize.zero
    @State private var closed = false
    @State private var glance: CGFloat = 0
    /// O desenho usa a caixa de 96 pontos dos outros personagens, com o zero no centro.
    private var unit: CGFloat { size / 96 }

    var body: some View {
        ZStack {
            // Atrás do corpo: a haste do fone e o broto.
            if look.trait == .phones { band }
            if look.trait == .sprout { sprout }
            if look.trait == .pencil { pencil }
            if let part = CompanionFamily.body { image(part).position(at(-3.25, 3.125)) }
            if look.trait == .cap { cap }
            eyes
            switch look.trait {
            case .glasses: glasses
            case .phones: cups
            case .tie: tie
            default: EmptyView()
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(mood == .asking ? -4 : 0), anchor: .bottom)
        .animation(animates ? .spring(duration: 0.5, bounce: 0.3) : nil, value: mood)
        .task(id: "\(animates)\(mood)") { await live() }
        .accessibilityHidden(true)
    }

    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size / 2 + x * unit, y: size / 2 + y * unit) }
    private func image(_ part: CompanionFamily.Part) -> some View {
        Image(decorative: part.image, scale: 1).resizable().interpolation(.high).frame(width: part.width * unit, height: part.height * unit)
    }
    private func path(_ build: (inout Path) -> Void) -> Path {
        var path = Path(); build(&path)
        return path.applying(CGAffineTransform(translationX: size / 2, y: size / 2).scaledBy(x: unit, y: unit))
    }
    private var paint: LinearGradient { LinearGradient(colors: [look.paint.light, look.paint.shade], startPoint: .top, endPoint: .bottom) }

    @ViewBuilder private var eyes: some View {
        let x = gaze.width * 3 + glance * 3.2, y = gaze.height * 2.4 + (mood == .working ? 2 : 0)
        ForEach(0..<2, id: \.self) { side in
            if mood == .happy {
                path { $0.move(to: CGPoint(x: -5, y: 2)); $0.addQuadCurve(to: CGPoint(x: 5, y: 2), control: CGPoint(x: 0, y: -8)) }
                    .stroke(Color(red: 0.95, green: 0.91, blue: 0.84), style: StrokeStyle(lineWidth: 4 * unit, lineCap: .round))
                    .offset(x: (side == 0 ? 4 : 19.5) * unit, y: 2 * unit)
            } else if let eye = side == 0 ? CompanionFamily.leftEye : CompanionFamily.rightEye {
                image(eye).scaleEffect(y: closed ? 0.08 : 1).position(at((side == 0 ? 4 : 19.5) + x, (side == 0 ? 2.1 : 1) + y))
            }
        }
    }

    private var glasses: some View {
        ZStack {
            path { $0.move(to: CGPoint(x: -6, y: 0)); $0.addQuadCurve(to: CGPoint(x: -27, y: -5), control: CGPoint(x: -17, y: -5)) }
                .stroke(paint, style: StrokeStyle(lineWidth: 3 * unit, lineCap: .round))
            path { $0.addEllipse(in: CGRect(x: -7, y: -8.6, width: 21, height: 21)); $0.addEllipse(in: CGRect(x: 13.5, y: -9.6, width: 20, height: 21)) }
                .stroke(paint, style: StrokeStyle(lineWidth: 3.4 * unit))
        }.shadow(color: .black.opacity(0.35), radius: unit, y: unit)
    }

    private var band: some View {
        path { $0.move(to: CGPoint(x: -36, y: 14)); $0.addCurve(to: CGPoint(x: 35, y: 10), control1: CGPoint(x: -36, y: -40), control2: CGPoint(x: 30, y: -42)) }
            .stroke(paint, style: StrokeStyle(lineWidth: 5.4 * unit, lineCap: .round))
    }
    private var cups: some View {
        ZStack {
            path { $0.addEllipse(in: CGRect(x: -45, y: 2, width: 16, height: 27)) }.fill(paint)
            path { $0.addEllipse(in: CGRect(x: 32, y: -2, width: 12, height: 25)) }.fill(paint)
        }.shadow(color: .black.opacity(0.35), radius: unit, y: unit)
    }

    private var cap: some View {
        ZStack {
            path {
                $0.move(to: CGPoint(x: -27, y: -4)); $0.addCurve(to: CGPoint(x: 5, y: -31), control1: CGPoint(x: -25, y: -22), control2: CGPoint(x: -12, y: -32))
                $0.addCurve(to: CGPoint(x: 32, y: -9), control1: CGPoint(x: 20, y: -31), control2: CGPoint(x: 31, y: -21)); $0.addQuadCurve(to: CGPoint(x: -27, y: -4), control: CGPoint(x: 2, y: -13)); $0.closeSubpath()
            }.fill(paint)
            // A aba, para a frente.
            path {
                $0.move(to: CGPoint(x: 6, y: -11)); $0.addQuadCurve(to: CGPoint(x: 45, y: -8), control: CGPoint(x: 32, y: -18))
                $0.addQuadCurve(to: CGPoint(x: 38, y: -3), control: CGPoint(x: 45, y: -3)); $0.addQuadCurve(to: CGPoint(x: 6, y: -11), control: CGPoint(x: 24, y: -10)); $0.closeSubpath()
            }.fill(look.paint.shade)
            path { $0.addEllipse(in: CGRect(x: 2, y: -34, width: 6, height: 4.4)) }.fill(look.paint.light)
        }.shadow(color: .black.opacity(0.4), radius: unit, y: 1.4 * unit)
    }

    private var tie: some View {
        ZStack {
            path {
                $0.move(to: CGPoint(x: 9, y: 23)); $0.addLine(to: CGPoint(x: 16.5, y: 23)); $0.addLine(to: CGPoint(x: 20, y: 38)); $0.addLine(to: CGPoint(x: 13, y: 45)); $0.addLine(to: CGPoint(x: 5.5, y: 38)); $0.closeSubpath()
            }.fill(paint)
            path { $0.addRoundedRect(in: CGRect(x: 6.6, y: 16.6, width: 12.4, height: 8), cornerSize: CGSize(width: 3, height: 3)) }.fill(look.paint.light)
        }.shadow(color: .black.opacity(0.4), radius: unit, y: unit)
    }

    /// Apoiado atrás da cabeça, com a ponta para cima.
    private var pencil: some View {
        ZStack {
            path { $0.addRoundedRect(in: CGRect(x: -4.6, y: -22, width: 9.2, height: 44), cornerSize: CGSize(width: 1.6, height: 1.6)) }.fill(paint)
            path { $0.addRect(CGRect(x: -1.3, y: -22, width: 2.6, height: 44)) }.fill(look.paint.light)
            path { $0.move(to: CGPoint(x: -4.6, y: -21.6)); $0.addLine(to: CGPoint(x: 0, y: -33)); $0.addLine(to: CGPoint(x: 4.6, y: -21.6)); $0.closeSubpath() }.fill(Color(red: 0.95, green: 0.87, blue: 0.72))
            path { $0.move(to: CGPoint(x: -1.7, y: -28.8)); $0.addLine(to: CGPoint(x: 0, y: -33)); $0.addLine(to: CGPoint(x: 1.7, y: -28.8)); $0.closeSubpath() }.fill(Color(white: 0.2))
        }.rotationEffect(.degrees(-24)).offset(x: -24 * unit, y: -12 * unit)
    }

    private var sprout: some View {
        ZStack {
            path { $0.move(to: CGPoint(x: 4, y: -18)); $0.addQuadCurve(to: CGPoint(x: 1, y: -31), control: CGPoint(x: 5, y: -26)) }.stroke(look.paint.shade, style: StrokeStyle(lineWidth: 3 * unit, lineCap: .round))
            path { $0.move(to: CGPoint(x: 1, y: -29)); $0.addCurve(to: CGPoint(x: -22, y: -37), control1: CGPoint(x: -4, y: -42), control2: CGPoint(x: -17, y: -43)); $0.addCurve(to: CGPoint(x: 1, y: -29), control1: CGPoint(x: -20, y: -27), control2: CGPoint(x: -7, y: -23)) }.fill(paint)
            path { $0.move(to: CGPoint(x: 2, y: -30)); $0.addCurve(to: CGPoint(x: 22, y: -44), control1: CGPoint(x: 1, y: -44), control2: CGPoint(x: 13, y: -48)); $0.addCurve(to: CGPoint(x: 2, y: -30), control1: CGPoint(x: 24, y: -32), control2: CGPoint(x: 12, y: -25)) }.fill(paint)
        }
    }

    private func live() async {
        closed = false; glance = 0
        guard animates, mood != .happy else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(mood == .working ? Int.random(in: 1100...1900) : Int.random(in: 2600...5200)))
            guard !Task.isCancelled else { return }
            if mood == .working { withAnimation(.easeInOut(duration: 0.28)) { glance = glance > 0 ? -0.6 : 1 } }
            withAnimation(.easeIn(duration: 0.07)) { closed = true }
            try? await Task.sleep(for: .milliseconds(100))
            withAnimation(.easeOut(duration: 0.12)) { closed = false }
        }
    }
}

/// O bot dentro do círculo, com o anel na cor dele.
struct BotRingAvatar: View {
    let look: BotLook
    var size: CGFloat = 34
    var mood = BotFigure.Mood.calm
    var animates = false
    var body: some View {
        Circle().fill(Color(red: 0.067, green: 0.067, blue: 0.075))
            .overlay { BotFigure(look: look, size: size * 0.84, mood: mood, animates: animates).offset(y: -size * 0.02) }.clipShape(Circle())
            .overlay { Circle().strokeBorder(look.paint.light, lineWidth: size > 36 ? 2 : 1.5) }.frame(width: size, height: size)
    }
}
