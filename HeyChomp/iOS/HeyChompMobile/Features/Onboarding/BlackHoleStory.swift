import AVFoundation
import SwiftUI
import UIKit

/// O buraco negro do primeiro uso, no formato do iPhone: três frases de aula e, no fim, o desenho
/// escapa e suga a tela de verdade. Só aparece para quem pergunta de buraco negro.
@MainActor final class BlackHoleStory {
    struct Line { let who: Agent, pt: String, en: String, length: Double; var text: String { tr(pt, en) } }
    struct Fall { let who: Agent, leaves: Double, shout: String }

    static func answers(_ question: String) -> Bool {
        question.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
            .range(of: #"\b(buracos? negros?|black ?holes?)\b"#, options: .regularExpression) != nil
    }

    static let lines = [
        Line(who: .chomp, pt: "É muita massa num ponto minúsculo. O espaço em volta afunda.", en: "It's a huge mass in a tiny point. The space around it sinks.", length: 5.6),
        Line(who: .chomp, pt: "A luz que chega perto demais cai junto e não volta.", en: "Light that gets too close falls in and never returns.", length: 5.4),
        Line(who: .chomp, pt: "Em volta fica um disco de gás, tão quente que brilha.", en: "Around it there's a disk of gas, so hot that it glows.", length: 5.2),
        Line(who: .chomp, pt: "Mas calma, isso aqui é só um desenho. Ele não puxa nada.", en: "But relax, this is only a drawing. It can't pull anything.", length: 5.4),
        Line(who: .rita, pt: "Chomp, fecha isso.", en: "Chomp, close that.", length: 2.2),
        Line(who: .gantt, pt: "Isso não estava na agenda!", en: "This was not on the calendar!", length: 5.6),
        Line(who: .chomp, pt: "Pronto, tudo no lugar. Ninguém conta pra Elinor.", en: "There, everything's back in place. Nobody tell Elinor.", length: 6),
    ]
    static let starts: [Double] = lines.reduce(into: [0.0]) { $0.append(($0.last ?? 0) + $1.length) }
    static let crew: [Agent] = [.rita, .ada, .gantt, .elinor, .toni]
    static var falls: [Fall] {
        [Fall(who: .rita, leaves: 0.5, shout: tr("Aaaaaah!", "Aaaaaah!")), Fall(who: .ada, leaves: 1.6, shout: tr("Eu não salvei!", "I didn't save!")), Fall(who: .elinor, leaves: 2.15, shout: tr("Meu cofrinho!", "My savings!")),
         Fall(who: .toni, leaves: 2.7, shout: tr("Uhuuuul!", "Woohooo!")), Fall(who: .gantt, leaves: 3.2, shout: tr("Nãããão!", "Nooooo!")), Fall(who: .chomp, leaves: 3.7, shout: tr("Eitaaaa!", "Whoaaaa!"))]
    }

    /// Com Reduzir Movimento a história para antes de sugar a tela.
    let calm: Bool
    var length: Double { calm ? Self.starts[3] : Self.starts[7] }
    static let sucks = starts[5], back = starts[6], pull = 1.35, columns = 9, rows = 18

    private var tiles: [Image] = []
    private var bodies: [Agent: Image] = [:]

    init(calm: Bool) {
        self.calm = calm
        for agent in Agent.allCases {
            guard let art = UIImage(named: agent.figure) else { continue }
            let height = 96.0, size = CGSize(width: height * art.size.width / max(1, art.size.height), height: height)
            bodies[agent] = Image(uiImage: UIGraphicsImageRenderer(size: size).image { _ in art.draw(in: CGRect(origin: .zero, size: size)) })
        }
    }

    /// A foto da tela que vai ser sugada, em ladrilhos. Sem ela o buraco suga só o fundo preto.
    func capture() {
        guard tiles.isEmpty, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let photo = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
        guard let whole = photo.cgImage else { return }
        let w = Double(whole.width) / Double(Self.columns), h = Double(whole.height) / Double(Self.rows)
        tiles = (0..<Self.columns * Self.rows).compactMap { i in whole.cropping(to: CGRect(x: Double(i % Self.columns) * w, y: Double(i / Self.columns) * h, width: w, height: h).integral).map { Image(decorative: $0, scale: 1) } }
        if tiles.count != Self.columns * Self.rows { tiles = [] }
    }

    static func line(at t: Double) -> Int { min(lines.count - 1, starts.lastIndex { t >= $0 } ?? 0) }

    // MARK: conta

    private func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
    private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
    private func ease(_ k: Double) -> Double { let k = clamp(k); return k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2 }
    private func noise(_ n: Double) -> Double { let v = sin(n * 127.1 + 311.7) * 43758.5453; return v - v.rounded(.down) }
    private func fade(_ g: GraphicsContext, _ alpha: Double) -> GraphicsContext { var copy = g; copy.opacity *= alpha; return copy }
    private func circle(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
    private func spiral(from p: CGPoint, to hole: CGPoint, _ u: Double, turns: Double = 2.6) -> (point: CGPoint, pull: Double) {
        let e = u * u * (3 - 2 * u) * 0.35 + u * u * 0.65, a = atan2(p.y - hole.y, p.x - hole.x) + turns * e, r = hypot(p.x - hole.x, p.y - hole.y) * (1 - e)
        return (CGPoint(x: hole.x + cos(a) * r, y: hole.y + sin(a) * r), e)
    }

    private static let amber = Color(hex: 0xF0B04A), cream = Color(hex: 0xFFDFAE), ember = Color(hex: 0xC8562F)

    // MARK: desenho

    func draw(_ context: GraphicsContext, size: CGSize, insets: EdgeInsets, time t: Double) {
        let W = size.width, H = size.height, all = CGRect(origin: .zero, size: size).insetBy(dx: -20, dy: -20)
        let floor = H - max(insets.bottom, 14), panel = CGRect(x: 14, y: insets.top + 58, width: W - 28, height: min(430, H * 0.53)), cage = CGPoint(x: panel.midX, y: panel.minY + 176)
        let center = CGPoint(x: W / 2, y: H * 0.46), leaves = Self.starts[3] + 2.4
        if t >= Self.back { comeback(context, t - Self.back, t, W, H, center, floor, all); return }

        let m = ease((t - leaves) / 1.8), hole = CGPoint(x: lerp(cage.x, center.x, m), y: lerp(cage.y, center.y, m) - sin(m * .pi) * 30)
        let grow = clamp((t - Self.starts[4]) / (Self.back - 1 - Self.starts[4])), swell = clamp((t - Self.back + 0.75) / 0.75)
        let radius = lerp(30, lerp(44, 92, grow), m) * (1 + 0.03 * sin(t * 9) * m) + pow(swell, 3) * H
        var g = context
        if m > 0 { g.translateBy(x: sin(t * 47) * 4 * grow, y: cos(t * 39) * 4 * grow) }
        g.fill(Path(all), with: .color(.black.opacity(0.62 * ease(t / 0.5))))

        if t >= Self.sucks - 0.1 {
            g.fill(Path(all), with: .radialGradient(Gradient(colors: [Color(hex: 0x3A2208), Color(hex: 0x120A04), .black]), center: hole, startRadius: 0, endRadius: H * 0.7))
            suckScreen(g, t, W, H, hole)
        }
        let torn = clamp((t - Self.sucks - 0.25) / Self.pull)
        if torn < 1 {
            var card = fade(g, ease(t / 0.45))
            if torn > 0 {
                let way = spiral(from: CGPoint(x: panel.midX, y: panel.midY), to: hole, torn, turns: 1.8), z = 1 - 0.95 * way.pull
                card.translateBy(x: way.point.x, y: way.point.y); card.rotate(by: .radians(way.pull * 4)); card.scaleBy(x: z, y: z); card.translateBy(x: -panel.midX, y: -panel.midY)
            }
            drawPanel(card, panel, cage, t, escaped: t >= leaves)
        }
        if m > 0 { glow(g, hole, radius, W * 0.7, 0.22 * m) }
        for i in 0..<Int(34 * m) {
            let n = Double(i), u = (t * 0.5 + noise(n)).truncatingRemainder(dividingBy: 1), a = noise(n + 50) * 2 * .pi + u * 3, r = radius + W * 0.8 * (1 - u) * (0.4 + noise(n + 9))
            g.stroke(Path { $0.addArc(center: hole, radius: r, startAngle: .radians(a), endAngle: .radians(a + 0.16), clockwise: false) }, with: .color((i % 4 == 0 ? Palette.accent : Self.cream).opacity(0.5 * u * grow)), lineWidth: 1.4)
        }
        // A equipe espia pela borda de baixo e sai voando na vez de cada um.
        for (i, who) in Self.crew.enumerated() {
            let seat = CGPoint(x: W * (0.12 + 0.19 * Double(i)), y: H), up = ease((t - Self.starts[4] + 0.5 - Double(i) * 0.14) / 0.4)
            guard up > 0, let fall = Self.falls.first(where: { $0.who == who }) else { continue }
            let u = clamp((t - Self.sucks - fall.leaves) / Self.pull)
            if u == 0 {
                let width = 96.0, height = width * 340 / 480
                g.draw(Image("Peek-\(who.rawValue)"), in: CGRect(x: seat.x - width / 2 + sin(t * 22 + Double(i)) * 2 * grow, y: H + (1 - up) * 90 - height * 250 / 340, width: width, height: height))
            } else { fly(g, who, from: CGPoint(x: seat.x, y: H - 40), to: hole, u) }
            shout(g, fall, at: CGPoint(x: seat.x, y: H - 78), t, W)
        }
        for index in [4, 5] {
            let u = t - Self.starts[index] - 0.1, line = Self.lines[index], seat = W * (0.12 + 0.19 * Double(Self.crew.firstIndex(of: line.who) ?? 0))
            // A frase do Gantt sai antes do grito da Ada; a da Rita, antes da frase dele.
            let stays = index == 4 ? line.length : 1.1
            if u > 0, u < stays { balloon(g, line.text, CGPoint(x: seat, y: H - 78), u, stays, W) }
        }
        if t >= leaves { blackHole(g, hole, radius, now: t, grains: Int(300 * min(1, pow(120 / radius, 1.5)))) }
        let last = clamp((t - Self.sucks - 3.7) / Self.pull), home = CGPoint(x: W * 0.5, y: panel.maxY + 44)
        if t >= Self.starts[4], last < 1 {
            let rise = ease((t - Self.starts[4]) / 0.4)
            if last > 0 { fly(g, .chomp, from: home, to: hole, last) } else { stand(fade(g, rise), .chomp, CGPoint(x: home.x + sin(t * 30) * 2 * grow, y: home.y + 38), 1, turn: sin(t * 22) * 0.05 * grow) }
            if let fall = Self.falls.last { shout(g, fall, at: CGPoint(x: home.x, y: home.y - 44), t, W) }
        }
        if swell > 0.72 { g.fill(Path(all), with: .color(.black.opacity((swell - 0.72) / 0.28))) }
    }

    private func suckScreen(_ g: GraphicsContext, _ t: Double, _ W: Double, _ H: Double, _ hole: CGPoint) {
        let tw = W / Double(Self.columns), th = H / Double(Self.rows), reach = hypot(W, H) / 2, shiver = Double(Int(t * 20))
        for i in tiles.indices {
            let p = CGPoint(x: (Double(i % Self.columns) + 0.5) * tw, y: (Double(i / Self.columns) + 0.5) * th)
            let leaves = Self.sucks + 3.2 * (0.72 * min(1, hypot(p.x - hole.x, p.y - hole.y) / reach) + 0.28 * noise(Double(i))), u = clamp((t - leaves) / 1.1)
            if u >= 1 { continue }
            var piece = g
            if u > 0 {
                let way = spiral(from: p, to: hole, u), z = 1 - 0.86 * way.pull
                piece.translateBy(x: way.point.x, y: way.point.y); piece.rotate(by: .radians((noise(Double(i)) - 0.5) * 7 * way.pull)); piece.scaleBy(x: z, y: z)
            } else {
                let tug = clamp((t - leaves + 0.5) / 0.5) * 3
                piece.translateBy(x: p.x + (noise(Double(i) + shiver) - 0.5) * tug, y: p.y + (noise(Double(i) + 7 + shiver) - 0.5) * tug)
            }
            piece.draw(tiles[i], in: CGRect(x: -tw / 2, y: -th / 2, width: tw + 1, height: th + 1))
        }
    }

    private func drawPanel(_ g: GraphicsContext, _ box: CGRect, _ hole: CGPoint, _ t: Double, escaped: Bool) {
        let shape = Path(roundedRect: box, cornerRadius: 28, style: .continuous)
        g.fill(shape, with: .color(Palette.card)); g.stroke(shape, with: .color(Palette.hairline), lineWidth: 1)
        g.draw(Text(tr("Como funcionam os buracos negros?", "How do black holes work?")).font(.headline).foregroundStyle(Palette.ink), at: CGPoint(x: box.minX + 20, y: box.minY + 20), anchor: .topLeading)
        var inside = g; inside.clip(to: Path(CGRect(x: box.minX + 1, y: box.minY + 50, width: box.width - 2, height: box.height - 150)))
        let mesh = ease(t / 3), third = ease((t - Self.starts[2]) / 1.4)
        grid(fade(inside, 1 - 0.75 * third), hole, box.width * 0.4, mesh)
        if t < Self.starts[2] + 1 {
            inside.fill(circle(hole, 15 * ease((t - 1.2) / 1.2) * (1 - third)), with: .color(.black)); inside.stroke(circle(hole, 15 * ease((t - 1.2) / 1.2)), with: .color(Self.cream.opacity(0.8 * (1 - third))), lineWidth: 1.5)
            rays(fade(inside, 1 - third), hole, box, clamp((t - Self.starts[1]) / 3.6))
        }
        if third > 0, !escaped { blackHole(inside, hole, 30, now: t, progress: third, grains: 300) }
        if escaped { g.draw(Text(tr("Ué. Cadê?", "Huh. Where did it go?")).font(.subheadline).foregroundStyle(Palette.muted), at: CGPoint(x: box.midX, y: hole.y)) }
        let index = min(3, Self.line(at: t)), line = Self.lines[index], words = line.text.split(separator: " "), said = Int((t - Self.starts[index]) * 3) + 1
        var caption = Text("")
        for (i, word) in words.enumerated() { caption = Text("\(caption)\(Text(word + " ").foregroundStyle(Palette.ink.opacity(i < said ? 1 : 0.3)))") }
        stand(g, .chomp, CGPoint(x: box.minX + 48, y: box.maxY - 20), 0.76)
        g.draw(g.resolve(caption.font(.body.weight(.medium))), in: CGRect(x: box.minX + 92, y: box.maxY - 88, width: box.width - 110, height: 80))
    }

    /// A malha do espaço, que afunda no meio.
    private func grid(_ g: GraphicsContext, _ c: CGPoint, _ half: Double, _ k: Double) {
        func at(_ x: Double, _ z: Double) -> CGPoint { CGPoint(x: c.x + x * half * (1 + 0.3 * z), y: c.y - 34 + z * 52 + 62 * k / (1 + (x * x + z * z) / 0.07)) }
        var path = Path()
        for j in 0..<11 {
            let fixed = Double(j) / 5 - 1
            for i in 0...40 { let s = Double(i) / 20 - 1, p = at(s, fixed); if i == 0 { path.move(to: p) } else { path.addLine(to: p) } }
            for i in 0...40 { let s = Double(i) / 20 - 1, p = at(fixed, s); if i == 0 { path.move(to: p) } else { path.addLine(to: p) } }
        }
        g.stroke(path, with: .color(Palette.ink.opacity(0.22 * k)), lineWidth: 1)
    }

    /// Cinco raios de luz: os de fora só entortam, os do meio caem.
    private lazy var paths: [[CGPoint]] = [-74.0, -46, -20, 38, 68].map { offset in
        var p = CGPoint(x: -190, y: offset), v = CGPoint(x: 1, y: 0), out = [p]
        for _ in 0..<420 {
            let r = max(8, hypot(p.x, p.y)), force = 1500 / (r * r * r)
            v.x -= p.x * force; v.y -= p.y * force
            let speed = hypot(v.x, v.y); v = CGPoint(x: v.x / speed, y: v.y / speed)
            p = CGPoint(x: p.x + v.x, y: p.y + v.y); out.append(p)
            if hypot(p.x, p.y) < 15 { break }
        }
        return out
    }
    private func rays(_ g: GraphicsContext, _ c: CGPoint, _ box: CGRect, _ k: Double) {
        guard k > 0 else { return }
        for path in paths {
            let shown = path.prefix(max(2, Int(420 * k))).map { CGPoint(x: c.x + $0.x, y: c.y + $0.y) }
            g.stroke(Path { $0.addLines(shown) }, with: .color(Self.cream.opacity(0.85)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            if let tip = shown.last, k < 1 { g.fill(circle(tip, 3), with: .color(.white)) }
        }
    }

    private func glow(_ g: GraphicsContext, _ c: CGPoint, _ inner: Double, _ outer: Double, _ alpha: Double) {
        g.fill(circle(c, outer), with: .radialGradient(Gradient(colors: [Self.amber.opacity(alpha), Self.amber.opacity(0)]), center: c, startRadius: min(inner, outer), endRadius: outer))
    }

    private func blackHole(_ g: GraphicsContext, _ c: CGPoint, _ r: Double, now: Double, progress p: Double = 1, grains: Int) {
        glow(g, c, r * 0.9, r * 2.7, 0.36 * p)
        disk(g, c, r, now: now, front: false, count: Int(Double(grains) * p))
        g.fill(circle(c, r * p), with: .color(.black))
        g.stroke(Path { $0.addArc(center: c, radius: r * 1.09, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * p), clockwise: false) }, with: .color(Self.cream), style: StrokeStyle(lineWidth: r * 0.07, lineCap: .round))
        disk(g, c, r, now: now, front: true, count: Int(Double(grains) * p))
    }

    private func disk(_ g: GraphicsContext, _ c: CGPoint, _ r: Double, now: Double, front: Bool, count: Int) {
        var bands = [Path](repeating: Path(), count: 6)
        for i in 0..<count {
            let far = 1.45 + pow(noise(Double(i)), 1.4) * 1.65, angle = noise(Double(i + 900)) * 2 * .pi + now * 1.9 / pow(far, 1.5)
            guard (sin(angle) > 0) == front else { continue }
            let heat = 1 - (far - 1.45) / 1.65, band = min(5, Int(heat * 6)), arc = 0.1 + 0.05 * heat
            for step in 0...3 {
                let a = angle - arc + arc * Double(step) / 3, point = CGPoint(x: c.x + cos(a) * r * far, y: c.y + sin(a) * r * far * 0.25)
                if step == 0 { bands[band].move(to: point) } else { bands[band].addLine(to: point) }
            }
        }
        for (band, path) in bands.enumerated() {
            let heat = (Double(band) + 0.5) / 6
            fade(g, 0.3 + 0.65 * heat).stroke(path, with: .color(heat > 0.72 ? Self.cream : heat > 0.35 ? Self.amber : Self.ember), style: StrokeStyle(lineWidth: r * (0.016 + 0.028 * heat)))
        }
    }

    // MARK: a equipe

    /// `foot` é onde ele pisa.
    private func stand(_ g: GraphicsContext, _ who: Agent, _ foot: CGPoint, _ scale: Double, turn: Double = 0, sx: Double = 1, sy: Double = 1) {
        guard let art = bodies[who] else { return }
        var c = g
        let drawn = c.resolve(art), h = 82 * scale, w = h * drawn.size.width / max(1, drawn.size.height)
        c.translateBy(x: foot.x, y: foot.y); c.rotate(by: .radians(turn)); c.scaleBy(x: sx, y: sy)
        c.draw(drawn, in: CGRect(x: -w / 2, y: -h, width: w, height: h))
    }

    private func fly(_ g: GraphicsContext, _ who: Agent, from: CGPoint, to hole: CGPoint, _ u: Double) {
        guard u < 1 else { return }
        let way = spiral(from: from, to: hole, u, turns: 3.4), z = 1 - 0.8 * way.pull
        stand(g, who, CGPoint(x: way.point.x, y: way.point.y + 41 * z), z, turn: way.pull * 9, sx: 1 - 0.25 * sin(u * .pi), sy: 1 + 0.5 * sin(u * .pi))
    }

    private static func speaks(_ fall: Fall) -> Double { fall.leaves - 0.4 }

    private func shout(_ g: GraphicsContext, _ fall: Fall, at tip: CGPoint, _ t: Double, _ W: Double) {
        // Um balão por vez: o de um some quando o do próximo começa.
        let speaks = Self.speaks(fall), next = Self.falls.map(Self.speaks).filter { $0 > speaks }.min() ?? .infinity
        let u = t - Self.sucks - speaks, stays = min(1.1, next - speaks)
        if u > 0, u < stays { balloon(g, fall.shout, tip, u, stays, W) }
    }

    private func balloon(_ g: GraphicsContext, _ text: String, _ tip: CGPoint, _ u: Double, _ stays: Double, _ W: Double) {
        let k = ease(u / 0.25), words = g.resolve(Text(text).font(.callout.weight(.medium)).foregroundStyle(Palette.ink)), room = min(W - 60, 270), size = words.measure(in: CGSize(width: room, height: 200))
        let w = size.width + 28, h = size.height + 18, x = min(max(tip.x - w * 0.35, 12), W - w - 12)
        var g = fade(g, k * clamp((stays - u) / 0.2))
        g.translateBy(x: tip.x, y: tip.y); g.scaleBy(x: 0.8 + 0.2 * k, y: 0.8 + 0.2 * k); g.translateBy(x: -tip.x, y: -tip.y)
        var shape = Path(roundedRect: CGRect(x: x, y: tip.y - h - 9, width: w, height: h), cornerRadius: 15, style: .continuous)
        let point = min(max(tip.x, x + 22), x + w - 22)
        shape.move(to: CGPoint(x: point - 8, y: tip.y - 9.5)); shape.addLine(to: CGPoint(x: point, y: tip.y)); shape.addLine(to: CGPoint(x: point + 8, y: tip.y - 9.5)); shape.closeSubpath()
        var shade = g; shade.addFilter(.shadow(color: .black.opacity(0.6), radius: 9))
        shade.fill(shape, with: .color(Palette.raised))
        g.draw(words, in: CGRect(x: x + 14, y: tip.y - h, width: size.width + 1, height: size.height))
    }

    static let landings = [0, 0.3, 0.5, 0.15, 0.85, 0.65]

    /// O portal abre sobre a tela de verdade, que nunca saiu do lugar, e a equipe cai do céu.
    private func comeback(_ g: GraphicsContext, _ u: Double, _ t: Double, _ W: Double, _ H: Double, _ center: CGPoint, _ floor: Double, _ all: CGRect) {
        let r = ease((u - 0.25) / 1.3) * hypot(W, H) * 0.6
        if u < 1.6 {
            var dark = Path(all); dark.addPath(circle(center, r))
            g.fill(dark, with: .color(.black), style: FillStyle(eoFill: true))
            if r > 0 { g.stroke(circle(center, r), with: .color(Self.amber), lineWidth: 14); g.stroke(circle(center, max(0, r - 7)), with: .color(Self.cream), lineWidth: 5) }
        }
        let out = 1 - clamp((t - Self.starts[7] + 0.5) / 0.5), g = fade(g, out)
        g.fill(Path(CGRect(x: 0, y: H * 0.6, width: W, height: H * 0.4)), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.92 * clamp((u - 1) / 0.5))]), startPoint: CGPoint(x: 0, y: H * 0.6), endPoint: CGPoint(x: 0, y: H * 0.78)))
        for (i, who) in ([.chomp] + Self.crew).enumerated() {
            let falls = 0.75 + Self.landings[i], a = clamp((u - falls) / 0.55), d = u - falls - 0.55, wobble = d > 0 ? exp(-d * 6) * sin(d * 20) : 0
            guard u >= falls else { continue }
            let flipped = who == .toni ? 1 - ease((d - 1.3) / 0.4) : 0
            stand(g, who, CGPoint(x: W * (0.1 + 0.16 * Double(i)), y: lerp(-60, floor, a * a) - 58 * flipped), 0.7, turn: (a < 1 ? (1 - a) * (i % 2 == 1 ? 5 : -5) : 0) + .pi * flipped, sx: 1 + 0.28 * wobble, sy: 1 - 0.28 * wobble)
        }
        if u > 1.7 { balloon(g, Self.lines[6].text, CGPoint(x: W * 0.12, y: floor - 64), u - 1.7, .infinity, W) }
    }
}

struct BlackHoleStoryView: View {
    let onEnd: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var story: BlackHoleStory?
    @State private var began = Date.now
    @State private var sound: AVAudioPlayer?

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .topTrailing) {
                if let story {
                    TimelineView(.animation) { frame in
                        Canvas { context, size in story.draw(context, size: size, insets: area.safeAreaInsets, time: min(story.length, frame.date.timeIntervalSince(began))) }
                    }
                    .ignoresSafeArea().contentShape(Rectangle())
                    .accessibilityElement().accessibilityLabel(tr("O Chomp explica buracos negros, e o desenho foge e suga a tela.", "Chomp explains black holes, and the drawing escapes and sucks in the screen."))
                }
                Button { finish() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(Palette.ink).frame(width: 44, height: 44).background(Circle().fill(Palette.raised)) }
                    .buttonStyle(.hapticPlain).padding(.trailing, 16).padding(.top, 4).accessibilityLabel(tr("Fechar", "Close"))
            }
        }
        .task { await play() }
        .onDisappear { hush() }
    }

    private func finish() { hush(); onEnd() }

    private func hush() {
        guard let sound else { return }
        sound.stop(); self.sound = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Voz, toque e avisos seguem o mesmo relógio do desenho.
    private func play() async {
        let made = BlackHoleStory(calm: calm)
        // Gravada enquanto a pessoa lia a tela; só espera aqui quem pediu depressa.
        let track = await StorySound.track(calm: calm)
        guard !Task.isCancelled else { return }
        // Vale mesmo com o iPhone no silencioso, como um vídeo que a pessoa mandou tocar.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        sound = track.flatMap { try? AVAudioPlayer(data: $0) }
        sound?.prepareToPlay()
        made.capture()
        story = made; began = .now; sound?.play()
        var cues: [(at: Double, run: () -> Void)] = BlackHoleStory.lines.enumerated().filter { !calm || $0.offset < 3 }.map { index, line in
            (BlackHoleStory.speaks(index), { if sound == nil { AccessibilityNotification.Announcement(line.text).post() } })
        }
        if !calm {
            let soft = UIImpactFeedbackGenerator(style: .soft), heavy = UIImpactFeedbackGenerator(style: .heavy)
            cues += (0..<44).map { index in (BlackHoleStory.starts[4] + Double(index) * 0.17, { soft.impactOccurred(intensity: 0.25 + 0.75 * Double(index) / 44) }) }
            cues += BlackHoleStory.landings.map { value in (BlackHoleStory.back + 1.3 + value, { heavy.impactOccurred() }) }
        }
        for cue in cues.sorted(by: { $0.at < $1.at }) {
            try? await Task.sleep(for: .seconds(max(0, cue.at - Date.now.timeIntervalSince(began))))
            guard !Task.isCancelled else { return }
            cue.run()
        }
        try? await Task.sleep(for: .seconds(max(0, made.length - Date.now.timeIntervalSince(began))))
        if !Task.isCancelled { onEnd() }
    }
}
