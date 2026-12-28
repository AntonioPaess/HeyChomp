import SwiftUI

/// O botão de claro e escuro. O sol desliza até o meio e vira eclipse, a tela escurece com ele, e o que sai do outro
/// lado é a lua. Na volta, o mesmo caminho ao contrário.
struct DayNightToggle: View {
    static var width: CGFloat { 96 }
    static var height: CGFloat { 36 }
    let isDark: Bool
    let words: (light: String, dark: String)
    let label: String
    let calm: Bool
    /// Troca as cores do app. Chamado no começo do eclipse, quando o botão está parado.
    let change: (Bool) -> Void
    @State private var started: Date?
    @State private var toDark = true

    var body: some View {
        Button(action: flip) {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: started == nil)) { time in
                Canvas { g, size in
                    let p = started.map { DayNightBrush.place(time.date.timeIntervalSince($0) / DayNightBrush.length) } ?? (isDark ? 1 : 0)
                    DayNightBrush.draw(g, size, place: started == nil || toDark ? p : 1 - p, now: time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000), words: words)
                }
            }
            .frame(width: Self.width, height: Self.height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label).accessibilityValue(isDark ? words.dark : words.light)
    }

    private func flip() {
        guard started == nil else { return }
        guard !calm else { change(!isDark); return }
        toDark = !isDark; started = .now
        let next = toDark
        Task {
            try? await Task.sleep(for: .seconds(DayNightBrush.length * 0.37)); change(next)
            try? await Task.sleep(for: .seconds(DayNightBrush.length * 0.65)); started = nil
        }
    }
}

enum DayNightBrush {
    static let length = 1.6
    /// Do sol (0) ao eclipse (0,5), uma pausa, e do eclipse à lua (1).
    static func place(_ u: Double) -> Double {
        u < 0.36 ? 0.5 * SceneBrush.ease(u / 0.36) : u < 0.64 ? 0.5 : 0.5 + 0.5 * SceneBrush.ease((u - 0.64) / 0.36)
    }

    static func draw(_ g: GraphicsContext, _ size: CGSize, place p: Double, now: Double, words: (light: String, dark: String)) {
        let night = SceneBrush.span(p, 0.12, 0.5), h = size.height
        func grey(_ day: Double, _ dark: Double, _ alpha: Double = 1) -> Color { Color(.sRGB, white: SceneBrush.mix(day, dark, night), opacity: alpha) }
        let track = CGRect(x: 4, y: 4, width: size.width - 8, height: h - 8), rail = Path(roundedRect: track, cornerRadius: track.height / 2, style: .continuous)
        g.fill(rail, with: .linearGradient(Gradient(colors: [grey(0.80, 0.09), grey(0.88, 0.15)]), startPoint: CGPoint(x: 0, y: 4), endPoint: CGPoint(x: 0, y: h - 4)))
        g.stroke(rail, with: .color(grey(0, 1, SceneBrush.mix(0.10, 0.16, night))), lineWidth: 1)

        // A palavra do lado que o botão deixou livre.
        func word(_ text: String, _ x: Double, _ alpha: Double, _ color: Color) {
            guard alpha > 0.01 else { return }
            var c = g; c.opacity = alpha
            c.draw(Text(verbatim: text).font(.system(size: 12, weight: .medium)).foregroundStyle(color), at: CGPoint(x: x, y: h / 2), anchor: .center)
        }
        let side = 38.0, left = side / 2 + 1, right = size.width - side / 2 - 1
        word(words.light, (left + side / 2 + track.maxX - 5) / 2, 1 - SceneBrush.span(p, 0.05, 0.3), Color(.sRGB, white: 0.28))
        word(words.dark, (right - side / 2 + track.minX + 5) / 2, SceneBrush.span(p, 0.7, 0.95), Color(.sRGB, white: 0.82))

        // O vidro que desliza, um pouco mais alto que o trilho.
        let x = SceneBrush.mix(left, right, p), y = h / 2, thumb = CGRect(x: x - side / 2, y: 0.75, width: side, height: h - 1.5)
        let glass = Path(roundedRect: thumb, cornerRadius: 13, style: .continuous)
        var lifted = g; lifted.addFilter(.shadow(color: .black.opacity(SceneBrush.mix(0.18, 0.5, night)), radius: 3, y: 1))
        lifted.fill(glass, with: .linearGradient(Gradient(colors: [grey(1, 0.27), grey(0.93, 0.13)]), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x, y: h)))
        g.stroke(glass, with: .linearGradient(Gradient(colors: [grey(1, 1, SceneBrush.mix(0.9, 0.42, night)), grey(0, 1, 0.12)]), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x, y: h)), lineWidth: 1)

        // O astro: raios que se recolhem, a sombra que atravessa e o anel do eclipse.
        let eclipse = 1 - min(1, abs(p - 0.5) / 0.22), r = 5.6 + 1.4 * SceneBrush.span(p, 0.1, 0.45)
        let amber = Color(.sRGB, red: 236 / 255, green: 158 / 255, blue: 40 / 255), cream = Color(.sRGB, red: 1, green: 223 / 255, blue: 174 / 255)
        let body = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        let rays = 1 - SceneBrush.span(p, 0.12, 0.34)
        if rays > 0 {
            for i in 0..<8 {
                let a = Double(i) * .pi / 4 + p * 2, from = r + 2.2, to = from + 2.8 * rays
                g.stroke(Path { $0.move(to: CGPoint(x: x + cos(a) * from, y: y + sin(a) * from)); $0.addLine(to: CGPoint(x: x + cos(a) * to, y: y + sin(a) * to)) }, with: .color(amber.opacity(rays)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
        }
        if eclipse > 0 {
            var glow = g; glow.clip(to: glass)
            let far = 17 + 1.5 * sin(now * 4)
            glow.fill(Path(ellipseIn: CGRect(x: x - far, y: y - far, width: far * 2, height: far * 2)),
                      with: .radialGradient(Gradient(colors: [amber.opacity(0.75 * eclipse), amber.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: r * 0.8, endRadius: far))
        }
        // A sombra vem de baixo à esquerda, para no meio e sai por cima à direita.
        let away = p < 0.5 ? -2.3 * r * (1 - SceneBrush.span(p, 0.2, 0.5)) : 0.62 * r * SceneBrush.span(p, 0.5, 0.86)
        let shade = Path(ellipseIn: CGRect(x: x + away * 0.85 - r * 0.92, y: y - away * 0.5 - r * 0.92, width: r * 1.84, height: r * 1.84))
        let lit = p < 0.5 ? (night < 0.5 ? amber : cream) : Color(.sRGB, white: 0.97)
        g.fill(body.subtracting(shade), with: .color(p < 0.5 ? amber : lit))
        if eclipse > 0 {
            var c = g; c.opacity = eclipse; c.clip(to: body)
            c.fill(shade, with: .color(.black))
            var ring = g; ring.opacity = eclipse
            ring.stroke(body, with: .color(cream), lineWidth: 1.3)
        }
    }
}
