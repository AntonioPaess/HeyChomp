import AppKit
import SwiftUI

enum LessonMath {
    static func clamp(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, v)) }
    static func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
    static func ease(_ k: Double) -> Double { k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2 }
    static func noise(_ n: Double) -> Double { let v = sin(n * 127.1 + 311.7) * 43758.5453; return v - v.rounded(.down) }
    /// A fatia `i` de `n` dentro do progresso `p`, com as fatias se sobrepondo.
    static func part(_ p: Double, _ i: Int, _ n: Int, _ over: Double = 0.5) -> Double {
        let length = 1 / (Double(n) - Double(n - 1) * over), k = (p - Double(i) * length * (1 - over)) / length
        return k > 0.998 ? 1 : clamp(k)
    }
}

/// As cores da aula. O buraco negro é a única coisa com luz própria.
enum LessonInk {
    static let card = Color(.sRGB, red: 22 / 255, green: 22 / 255, blue: 24 / 255)
    static let ink = Color(.sRGB, red: 245 / 255, green: 245 / 255, blue: 247 / 255)
    static let body = Color(.sRGB, red: 210 / 255, green: 210 / 255, blue: 216 / 255)
    static let muted = Color(.sRGB, red: 142 / 255, green: 142 / 255, blue: 150 / 255)
    static let mint = Color(.sRGB, red: 62 / 255, green: 220 / 255, blue: 154 / 255)
    static let amber = Color(.sRGB, red: 240 / 255, green: 176 / 255, blue: 74 / 255)
    static let cream = Color(.sRGB, red: 1, green: 223 / 255, blue: 174 / 255)
    static let ember = Color(.sRGB, red: 200 / 255, green: 86 / 255, blue: 47 / 255)
}

/// Traços que a aula usa por cima do `GraphicsContext`.
@MainActor enum LessonBrush {
    private static var widths: [String: Double] = [:]
    private static func nsWeight(_ weight: Font.Weight) -> NSFont.Weight { weight == .medium ? .medium : weight == .semibold ? .semibold : weight == .light ? .light : .regular }
    static func width(_ text: String, _ size: Double, _ weight: Font.Weight = .regular) -> Double {
        let key = "\(size)|\(weight)|\(text)"
        if let known = widths[key] { return known }
        if widths.count > 2000 { widths.removeAll() }
        let value = Double((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: nsWeight(weight))]).width)
        widths[key] = value
        return value
    }
    static func lines(_ text: String, _ width: Double, _ size: Double, _ weight: Font.Weight = .regular) -> [String] {
        var out: [String] = [], line = ""
        for word in text.split(separator: " ") {
            let longer = line.isEmpty ? String(word) : line + " " + word
            if Self.width(longer, size, weight) > width, !line.isEmpty { out.append(line); line = String(word) } else { line = longer }
        }
        return out + [line]
    }
    static func height(_ text: String, _ width: Double, _ size: Double, _ weight: Font.Weight = .regular) -> Double { Double(lines(text, width, size, weight).count) * size * 1.32 }

    enum Align { case leading, trailing }
    /// Escreve até `reveal` e devolve onde a caneta está; `nil` quando terminou.
    @discardableResult
    static func write(_ g: GraphicsContext, _ text: String, _ x: Double, _ y: Double, _ width: Double, _ size: Double, _ reveal: Double = 1,
                      weight: Font.Weight = .regular, color: Color = LessonInk.ink, align: Align = .leading) -> CGPoint? {
        guard reveal > 0 else { return nil }
        let all = lines(text, width, size, weight)
        var left = Int((Double(all.reduce(0) { $0 + $1.count }) * min(1, reveal)).rounded(.up)), tip: CGPoint?
        for (i, line) in all.enumerated() where left > 0 {
            let seen = String(line.prefix(left)); left -= line.count
            let x0 = align == .trailing ? x - Self.width(line, size, weight) : x, y0 = y + Double(i) * size * 1.32
            g.draw(Text(verbatim: seen).font(.system(size: size, weight: weight)).foregroundStyle(color), at: CGPoint(x: x0, y: y0), anchor: .topLeading)
            if reveal < 1 { tip = CGPoint(x: x0 + Self.width(seen, size, weight) + 4, y: y0 + size * 0.6) }
        }
        return tip
    }
    static func fade(_ g: GraphicsContext, _ alpha: Double) -> GraphicsContext { var copy = g; copy.opacity *= alpha; return copy }
    static func box(_ g: GraphicsContext, _ rect: CGRect, _ radius: Double, _ color: Color) { g.fill(Path(roundedRect: rect, cornerRadius: radius, style: .continuous), with: .color(color)) }
    static func dot(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        guard r > 0 else { return }
        g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }
    static func line(_ g: GraphicsContext, _ points: [CGPoint], _ color: Color, _ width: Double) {
        guard points.count > 1 else { return }
        g.stroke(Path { $0.addLines(points) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
    static func glow(_ g: GraphicsContext, _ x: Double, _ y: Double, _ inner: Double, _ outer: Double, _ color: Color, _ alpha: Double) {
        g.fill(Path(ellipseIn: CGRect(x: x - outer, y: y - outer, width: outer * 2, height: outer * 2)),
               with: .radialGradient(Gradient(colors: [color.opacity(alpha), color.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: inner, endRadius: outer))
    }

    // MARK: o buraco negro

    /// Brilho, disco de trás, sombra, anel e disco da frente.
    static func blackHole(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, now: Double, progress p: Double = 1, grains: Int = 460) {
        glow(fade(g, p), x, y, r * 0.9, r * 2.7, LessonInk.amber, 0.36)
        disk(g, x, y, r, now: now, front: false, count: Int(Double(grains) * p))
        dot(g, x, y, r * p, .black)
        g.stroke(Path { $0.addArc(center: CGPoint(x: x, y: y), radius: r * 1.09, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * p), clockwise: false) },
                 with: .color(LessonInk.cream), style: StrokeStyle(lineWidth: r * 0.07, lineCap: .round))
        disk(g, x, y, r, now: now, front: true, count: Int(Double(grains) * p))
    }
    private static func disk(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, now: Double, front: Bool, count: Int) {
        // Grãos de brilho parecido vão no mesmo traço: 12 desenhos por quadro em vez de centenas.
        var bands = [Path](repeating: Path(), count: 6)
        for i in 0..<count {
            let far = 1.45 + pow(LessonMath.noise(Double(i)), 1.4) * 1.65, angle = LessonMath.noise(Double(i + 900)) * 2 * .pi + now * 1.9 / pow(far, 1.5)
            guard (sin(angle) > 0) == front else { continue }
            let heat = 1 - (far - 1.45) / 1.65, band = min(5, Int(heat * 6)), arc = 0.1 + 0.05 * heat
            for step in 0...3 {
                let a = angle - arc + arc * Double(step) / 3, point = CGPoint(x: x + cos(a) * r * far, y: y + sin(a) * r * far * 0.25)
                if step == 0 { bands[band].move(to: point) } else { bands[band].addLine(to: point) }
            }
        }
        for (band, path) in bands.enumerated() {
            let heat = (Double(band) + 0.5) / 6
            fade(g, 0.3 + 0.65 * heat).stroke(path, with: .color(heat > 0.72 ? LessonInk.cream : heat > 0.35 ? LessonInk.amber : LessonInk.ember), style: StrokeStyle(lineWidth: r * (0.016 + 0.028 * heat), lineCap: .butt))
        }
    }

    // MARK: a equipe

    private struct Sprite { var body: [CompanionArtLayer], eyes: [CompanionArtLayer], accent: CompanionArtLayer? }
    private static var sprites: [LocalChatPersona: Sprite] = [:]
    /// O corpo vem em 1254 pixels; na aula ele tem uns 100 pontos. Reduz uma vez só.
    private static func small(_ layer: CompanionArtLayer) -> CompanionArtLayer {
        let w = Int(layer.width * 4), h = Int(layer.height * 4)
        guard layer.image.width > w, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return layer }
        context.interpolationQuality = .high
        context.draw(layer.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage().map { CompanionArtLayer(image: $0, x: layer.x, y: layer.y, width: layer.width, height: layer.height) } ?? layer
    }
    private static func sprite(_ persona: LocalChatPersona) -> Sprite {
        if let known = sprites[persona] { return known }
        let layers = companionArtLayers(persona.avatar).mapValues(small)
        let made = Sprite(body: [layers["body"], persona == .ada ? layers["accent"] : nil].compactMap { $0 }, eyes: [layers["eye0"], layers["eye1"]].compactMap { $0 }, accent: persona == .sig ? layers["accent"] : nil)
        sprites[persona] = made
        return made
    }
    /// `x, y` é onde ele pisa; `s` é o tamanho de cada ponto do desenho.
    static func companion(_ g: GraphicsContext, _ persona: LocalChatPersona, _ x: Double, _ y: Double, _ s: Double, look: CGPoint = .zero, now: Double,
                          turn: Double = 0, sx: Double = 1, sy: Double = 1, happy: Bool = false) {
        let art = sprite(persona), sleepy = persona == .elinor || persona == .rita
        let base = persona == .sig ? 92.2 : persona == .ada ? 78.7 : 89.3
        var c = g
        c.translateBy(x: x, y: y); c.rotate(by: .radians(turn)); c.scaleBy(x: sx, y: sy * (1 + 0.012 * sin(now * 1.8)))
        func place(_ layer: CompanionArtLayer, dx: Double = 0, dy: Double = 0, squash: Double = 1) {
            let w = layer.width * s, h = layer.height * s * squash
            c.draw(Image(decorative: layer.image, scale: 1), in: CGRect(x: (layer.x + dx) * s - w / 2, y: (48 - layer.y + dy - base) * s - h / 2, width: w, height: h))
        }
        art.body.forEach { place($0) }
        let blink = !sleepy && now.truncatingRemainder(dividingBy: 4.3) < 0.12 ? 0.1 : 1.0
        for eye in art.eyes {
            let dx = look.x * (persona == .rita ? 0.35 : 1.3), dy = look.y * (sleepy ? 0.2 : 1)
            if happy, persona == .sig {
                let center = CGPoint(x: (eye.x + dx) * s, y: (47 - eye.y + dy - base) * s)
                c.stroke(Path { $0.addArc(center: center, radius: 4 * s, startAngle: .radians(0.25), endAngle: .radians(2.9), clockwise: false) }, with: .color(Color(.sRGB, red: 0.957, green: 0.925, blue: 0.847)), style: StrokeStyle(lineWidth: 2.2 * s, lineCap: .round))
            } else { place(eye, dx: dx, dy: dy, squash: blink) }
        }
    }
    /// A arte dos ícones: espiando, com as mãos na borda. `y` é onde as mãos acabam.
    static func peek(_ g: GraphicsContext, _ persona: LocalChatPersona, _ x: Double, _ y: Double, _ width: Double) {
        let h = width * 340 / 480, hands = h * 274 / 340
        var g = g
        // O que a arte tem abaixo das mãos fica atrás da borda.
        var seen = Path(CGRect(x: x - width / 2, y: y - hands, width: width, height: hands))
        // O sinal de código da Ada começa entre as mãos.
        if persona == .ada { seen = seen.subtracting(Path(CGRect(x: x - width * 0.18, y: y - h * 24 / 340, width: width * 0.36, height: h))) }
        g.clip(to: seen)
        g.draw(Image("Peek-\(persona.rawValue)"), in: CGRect(x: x - width / 2, y: y - hands, width: width, height: h))
    }
    /// A estrela da faísca, parada, para marcar um item.
    static func star(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double) {
        guard r > 0, let accent = sprite(.sig).accent else { return }
        g.draw(Image(decorative: accent.image, scale: 1), in: CGRect(x: x - r, y: y - r * 1.13, width: r * 2, height: r * 2.27))
    }
    static func spark(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, now: Double) {
        glow(g, x, y, 0, r * 2.6, LessonInk.mint, 0.33)
        guard let accent = sprite(.sig).accent else { return }
        var c = g; c.translateBy(x: x, y: y); c.rotate(by: .radians(sin(now * 2) * 0.12))
        c.draw(Image(decorative: accent.image, scale: 1), in: CGRect(x: -r, y: -r * 1.13, width: r * 2, height: r * 2.27))
    }
    static func ring(_ persona: LocalChatPersona) -> Color {
        switch persona {
        case .sig: LessonInk.mint
        case .rita: Color(.sRGB, red: 219 / 255, green: 156 / 255, blue: 246 / 255)
        case .ada: Color(.sRGB, red: 20 / 255, green: 151 / 255, blue: 165 / 255)
        case .gantt: Color(.sRGB, red: 243 / 255, green: 227 / 255, blue: 52 / 255)
        case .elinor: Color(.sRGB, red: 207 / 255, green: 123 / 255, blue: 3 / 255)
        case .toni: Color(.sRGB, red: 169 / 255, green: 110 / 255, blue: 252 / 255)
        }
    }
}
