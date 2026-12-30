import SwiftUI

/// Quem está em cena: alguém da equipe ou um bot, com o enfeite e a cor dele.
enum SceneCast: Equatable {
    enum Wear: String { case glasses, headphones, cap, sprout, tie, pencil }
    case chomp, rita, ada, gantt, elinor, toni
    case bot(Color, Wear, seed: Int)

    static func seed(_ id: String) -> Int { id.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } }
}

/// Cada um fazendo o seu, em miniatura e em laço: o Chomp distribui, a Rita lê, a Ada programa, o Gantt confere a
/// agenda, a Elinor faz contas e o Toni procura no mapa. Fica no chat vazio e ao lado de "pensando".
struct TeamScene: View {
    static let size = CGSize(width: 124, height: 54)
    /// O que o bot faz: mudar, rodar ou conferir. Sem isso, as três se revezam.
    enum Act: Int { case blocks, gears, checklist }
    let cast: SceneCast
    var act: Act? = nil
    /// Com vários ao mesmo tempo e por horas, metade dos quadros poupa bateria e ainda se move bem.
    var pace = 30.0
    var scale = 0.74
    let ink: SceneInk
    let calm: Bool
    /// No chat vazio ela descansa depois de um tempo, para não gastar bateria com a tela parada.
    var lasts: Double = .infinity
    @State private var since = Date.now
    @State private var rested = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / pace, paused: calm || rested)) { time in
            Canvas { g, _ in
                var g = g; g.scaleBy(x: scale, y: scale)
                let t = calm || rested ? SceneBrush.still : max(0, time.date.timeIntervalSince(since))
                SceneBrush.team(g, cast, act: act, ink: ink, at: t)
            }
        }
        .frame(width: Self.size.width * scale, height: Self.size.height * scale)
        .task { guard !calm, lasts.isFinite, (try? await Task.sleep(for: .seconds(lasts))) != nil else { return }; rested = true }
        .accessibilityHidden(true)
    }
}

/// Só o rosto, parado: quem espera, quem terminou e quem precisa de você.
struct SceneFace: View {
    let cast: SceneCast
    var happy = false
    var size: CGFloat = 38
    var body: some View {
        Canvas { g, _ in var g = g; g.scaleBy(x: size / 40, y: size / 40); g.translateBy(x: 20, y: -13); SceneBrush.face(g, cast, happy: happy) }
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension SceneBrush {
    static func face(_ g: GraphicsContext, _ cast: SceneCast, happy: Bool) { actor(g, cast, 0, look: (0.2, 0.1), at: 0.5, happy: happy) }
    static let loop = 10.0
    /// O instante que conta a cena inteira quando nada pode se mexer.
    static let still = 6.0
    private static let ground = 51.0
    private static func hex(_ v: UInt32) -> Color { Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
    private static let cream = hex(0xF6E8D2), sand = hex(0xDCC9AC), grape = hex(0x8B5BC9), lilac = hex(0xDB9CF6), leaf = hex(0x6FBF50), teal = hex(0x2BB5A8), deep = hex(0x0E3437), sun = hex(0xF6C83A), gold = hex(0xF0A02A), coal = hex(0x2A2B32), mint = hex(0x3EDC9A)

    private static func faded(_ g: GraphicsContext, _ alpha: Double) -> GraphicsContext { var copy = g; copy.opacity *= min(1, max(0, alpha)); return copy }
    private static func path(_ g: GraphicsContext, _ color: Color, _ width: Double, closed: Bool = false, _ points: [(Double, Double)]) {
        g.stroke(Path { p in p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }); if closed { p.closeSubpath() } }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
    private static func box(_ g: GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ color: Color) {
        guard w > 0, h > 0 else { return }
        g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: min(r, w / 2, h / 2), style: .continuous), with: .color(color))
    }
    /// O papel é claro nos dois temas: um fio em volta separa ele do fundo claro.
    private static func rim(_ g: GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ ink: SceneInk) {
        guard w > 0, h > 0 else { return }
        g.stroke(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous), with: .color(ink.ink.opacity(0.22)), lineWidth: 0.6)
    }
    private static func disc(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ color: Color) { if r > 0 { g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color)) } }
    private static func ring(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ color: Color, _ width: Double) { if r > 0 { g.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color), lineWidth: width) } }
    /// Chega um pouco além do lugar e volta.
    private static func pop(_ t: Double, _ a: Double, _ b: Double) -> Double { let x = min(1, max(0, (t - a) / (b - a))), y = x - 1; return 1 + 2.4 * y * y * y + 1.4 * y * y }

    static func team(_ g: GraphicsContext, _ cast: SceneCast, act: TeamScene.Act? = nil, ink: SceneInk, at time: Double) {
        let t = time.truncatingRemainder(dividingBy: loop)
        var g = g; g.clip(to: Path(CGRect(origin: .zero, size: TeamScene.size)))
        path(g, ink.ink.opacity(0.18), 0.9, [(2, ground), (122, ground)])
        switch cast {
        case .chomp: orchestra(g, ink, t)
        case .rita: article(g, ink, t)
        case .ada: code(g, ink, t)
        case .gantt: board(g, ink, t)
        case .elinor: sums(g, ink, t)
        case .toni: map(g, ink, t)
        case .bot(let color, _, let seed):
            switch act?.rawValue ?? (seed + Int(time / loop)) % 3 {
            case 0: blocks(g, cast, color, ink, t)
            case 1: gears(g, cast, color, ink, t)
            default: checklist(g, cast, color, ink, t)
            }
        }
    }

    // MARK: o corpo

    /// Um personagem de 32 pontos, na mesma forma da arte grande. `look` vai de -1 a 1.
    private static func actor(_ g: GraphicsContext, _ cast: SceneCast, _ x: Double, look: (Double, Double), at t: Double, happy: Bool = false, hop: Double = 0, hands: [(Double, Double)] = []) {
        let breath = 1 + 0.018 * sin(t * 2.6), shut = [2.1, 5.3, 8.6].contains { t > $0 && t < $0 + 0.13 }
        var c = g; c.translateBy(x: x, y: ground - hop); c.scaleBy(x: 0.163, y: 0.163 * breath); c.translateBy(x: -118, y: -206)
        let body = Path { p in
            p.move(to: CGPoint(x: 20, y: 152)); p.addCurve(to: CGPoint(x: 130, y: 54), control1: CGPoint(x: 24, y: 104), control2: CGPoint(x: 72, y: 54))
            p.addCurve(to: CGPoint(x: 216, y: 154), control1: CGPoint(x: 184, y: 54), control2: CGPoint(x: 216, y: 104)); p.addCurve(to: CGPoint(x: 116, y: 206), control1: CGPoint(x: 216, y: 190), control2: CGPoint(x: 176, y: 206))
            p.addCurve(to: CGPoint(x: 20, y: 152), control1: CGPoint(x: 54, y: 206), control2: CGPoint(x: 17, y: 192)); p.closeSubpath()
        }
        let violet = cast == .ada, rim = violet ? hex(0x8A68B4) : hex(0x5A5B66), skin = violet ? hex(0x5E447F) : hex(0x34353D)
        var wear: SceneCast.Wear?, tint = lilac
        switch cast { case .rita: wear = .glasses; case .gantt: wear = .cap; case .toni: wear = .headphones; tint = hex(0xA96EFC); case .bot(let color, let own, _): wear = own; tint = color; case .chomp, .ada, .elinor: break }
        let sprouts = cast == .rita || cast == .elinor
        if sprouts || wear == .sprout { sprout(c, sprouts ? leaf : tint, sprouts ? hex(0x4E9A3C) : tint) }
        if wear == .pencil { var d = c; d.translateBy(x: 60, y: 84); d.rotate(by: .degrees(-24)); box(d, -9, -56, 18, 90, 3, tint); d.fill(Path { $0.addLines([CGPoint(x: -9, y: -56), CGPoint(x: 0, y: -80), CGPoint(x: 9, y: -56)]) }, with: .color(cream)) }
        c.fill(body, with: .color(rim))
        var inner = c; inner.clip(to: body); inner.translateBy(x: 8, y: 11); inner.fill(body, with: .color(skin))
        if cast == .chomp { star(c, 180, 50, 25 * (1 + 0.12 * sin(t * 3)), mint) }

        let dx = look.0 * 12, dy = look.1 * 11
        for (at, high) in [(120.0, 126.0), (166.0, 123.0)] {
            if wear == .glasses { disc(c, at, high, 21, hex(0x1B1C20)) }
            let closed = happy || cast == .elinor
            if closed {
                let up = happy ? -1.0 : 1
                c.stroke(Path { $0.move(to: CGPoint(x: at - 12 + dx * 0.5, y: high - up * 4)); $0.addQuadCurve(to: CGPoint(x: at + 12 + dx * 0.5, y: high - up * 4), control: CGPoint(x: at + dx * 0.5, y: high + up * 16)) }, with: .color(cream), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            } else {
                let tall = shut ? 2.0 : wear == .glasses ? 9 : 17, wide = wear == .glasses ? 8.0 : 11.5, move = wear == .glasses ? 0.75 : 1
                c.fill(Path(ellipseIn: CGRect(x: at + dx * move - wide, y: high + dy * move - tall, width: wide * 2, height: tall * 2)), with: .color(cream))
            }
        }
        switch wear {
        case .glasses:
            ring(c, 120, 126, 23, tint, 9); ring(c, 166, 123, 23, tint, 9); path(c, tint, 8, [(96, 128), (78, 132)]); path(c, tint, 8, [(189, 121), (202, 119)])
        case .headphones:
            c.stroke(Path { $0.move(to: CGPoint(x: 26, y: 140)); $0.addCurve(to: CGPoint(x: 214, y: 136), control1: CGPoint(x: 26, y: 6), control2: CGPoint(x: 208, y: 6)) }, with: .color(tint), style: StrokeStyle(lineWidth: 15, lineCap: .round))
            box(c, 6, 118, 34, 66, 15, tint); box(c, 200, 114, 32, 66, 15, tint)
        case .cap:
            let hat = cast == .gantt ? sun : tint, dark = cast == .gantt ? hex(0xD9A21C) : tint
            c.fill(Path { $0.move(to: CGPoint(x: 58, y: 96)); $0.addCurve(to: CGPoint(x: 122, y: 20), control1: CGPoint(x: 56, y: 48), control2: CGPoint(x: 88, y: 22)); $0.addCurve(to: CGPoint(x: 192, y: 78), control1: CGPoint(x: 160, y: 18), control2: CGPoint(x: 186, y: 40)); $0.closeSubpath() }, with: .color(hat))
            if cast == .gantt { path(c, hex(0xFFDD69), 17, [(114, 30), (122, 82)]) }
            path(c, dark, 14, [(46, 100), (206, 78)])
        case .tie: c.fill(Path { $0.addLines([CGPoint(x: 134, y: 156), CGPoint(x: 156, y: 156), CGPoint(x: 164, y: 190), CGPoint(x: 145, y: 204), CGPoint(x: 126, y: 190)]); $0.closeSubpath() }, with: .color(tint))
        case .sprout, .pencil, nil: break
        }
        for hand in hands { disc(g, hand.0, hand.1, 2.9, rim); disc(g, hand.0 + 0.3, hand.1 + 0.4, 2.3, skin) }
    }

    private static func sprout(_ c: GraphicsContext, _ light: Color, _ dark: Color) {
        var c = c; c.translateBy(x: 112, y: 64); c.scaleBy(x: 0.82, y: 0.82)
        c.stroke(Path { $0.move(to: CGPoint(x: 0, y: 6)); $0.addQuadCurve(to: CGPoint(x: 6, y: -24), control: CGPoint(x: -1, y: -10)) }, with: .color(dark), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        c.fill(Path { $0.move(to: CGPoint(x: -2, y: -8)); $0.addCurve(to: CGPoint(x: -58, y: -30), control1: CGPoint(x: -12, y: -34), control2: CGPoint(x: -36, y: -40)); $0.addCurve(to: CGPoint(x: -2, y: -8), control1: CGPoint(x: -52, y: -8), control2: CGPoint(x: -26, y: 2)) }, with: .color(light))
        c.fill(Path { $0.move(to: CGPoint(x: 4, y: -16)); $0.addCurve(to: CGPoint(x: 50, y: -72), control1: CGPoint(x: -2, y: -46), control2: CGPoint(x: 18, y: -70)); $0.addCurve(to: CGPoint(x: 4, y: -16), control1: CGPoint(x: 56, y: -42), control2: CGPoint(x: 36, y: -16)) }, with: .color(light))
    }
    private static func star(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        g.fill(Path { p in
            p.move(to: CGPoint(x: x, y: y - r))
            for (a, b) in [((x + r * 0.86, y), (x + r * 0.17, y - r * 0.17)), ((x, y + r), (x + r * 0.17, y + r * 0.17)), ((x - r * 0.86, y), (x - r * 0.17, y + r * 0.17)), ((x, y - r), (x - r * 0.17, y - r * 0.17))] { p.addQuadCurve(to: CGPoint(x: a.0, y: a.1), control: CGPoint(x: b.0, y: b.1)) }
        }, with: .color(color))
    }
    private static func tick(_ g: GraphicsContext, _ x: Double, _ y: Double, _ k: Double, _ part: Double, _ color: Color, _ width: Double) {
        guard part > 0 else { return }
        g.stroke(Path { $0.addLines([CGPoint(x: x - 2 * k, y: y), CGPoint(x: x - 0.5 * k, y: y + 1.6 * k), CGPoint(x: x + 2.4 * k, y: y - 1.8 * k)]) }.trimmedPath(from: 0, to: min(1, part)), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
    private static func aim(_ from: (Double, Double), _ to: (Double, Double)) -> (Double, Double) { let x = to.0 - from.0, y = to.1 - from.1, far = max(1, hypot(x, y)); return (x / far, y / far) }
    private static func cheer(_ t: Double, _ a: Double, _ b: Double) -> Double { t > a && t < b ? abs(sin((t - a) * 7)) * 3.4 * (1 - span(t, b - 0.5, b)) : 0 }

    // MARK: Chomp abre o grafo da equipe e passa o trabalho

    private static func orchestra(_ g: GraphicsContext, _ ink: SceneInk, _ t: Double) {
        let hub = (33.0, 27.0), away = span(t, 8.9, 9.5), colors = [lilac, hex(0x1FA9B8), sun, gold, hex(0xA96EFC)]
        let nodes = [(56.0, 11.0), (84.0, 8.0), (110.0, 19.0), (99.0, 40.0), (68.0, 36.0)]
        func shown(_ i: Int) -> Double { pop(t, 0.4 + Double(i) * 0.16, 0.85 + Double(i) * 0.16) * (1 - away) }
        func place(_ i: Int) -> (Double, Double) { let k = min(1, shown(i)); return (mix(hub.0, nodes[i].0, k), mix(hub.1, nodes[i].1 + sin(t * 1.7 + Double(i) * 1.3) * 0.9, k)) }
        func sent(_ i: Int) -> Double { 1.7 + Double(i) * 0.75 }
        var look = (0.8, -0.3)
        for i in nodes.indices where shown(i) > 0.02 {
            let a = place(i), b = place((i + 1) % nodes.count), lit = span(t, sent(i) + 0.4, sent(i) + 0.6)
            path(g, ink.ink.opacity(0.22), 0.9, [hub, a]); if i < 4 { path(g, ink.ink.opacity(0.14), 0.8, [a, b]) }
            if lit > 0 { path(faded(g, lit), colors[i].opacity(0.75), 1.1, [hub, a]) }
            if t > sent(i), t < sent(i) + 0.75 { look = aim((26, 32), a) }
        }
        for i in nodes.indices where shown(i) > 0.02 {
            let a = place(i), go = (t - sent(i)) / 0.45, back = (t - 5.9 - Double(i) * 0.12) / 0.6, lit = span(t, sent(i) + 0.4, sent(i) + 0.6)
            let bump = go > 1 && go < 1.8 ? sin((go - 1) / 0.8 * .pi) * 1.6 : 0, r = max(0.1, 5.6 * shown(i)) + bump
            disc(g, a.0, a.1, r, lit > 0.5 ? hex(0x34353D) : ink.card); ring(g, a.0, a.1, r, lit > 0.5 ? colors[i] : ink.ink.opacity(0.4), 1.3)
            if lit > 0.5 { disc(g, a.0 - 1.1, a.1 - 0.4, 0.75, cream); disc(g, a.0 + 1.9, a.1 - 0.5, 0.75, cream) }
            if go > 0, go < 1 { disc(g, mix(hub.0, a.0, go), mix(hub.1, a.1, go), 2, colors[i]) }
            if back > 0, back < 1 { disc(g, mix(a.0, hub.0, back), mix(a.1, hub.1, back), 2, colors[i]) }
        }
        let glad = t > 6.9 && t < 8.6
        if t > 6.4, t < 7.4 { ring(faded(g, 1 - span(t, 6.6, 7.4)), hub.0 - 5, hub.1, 5 + 12 * span(t, 6.4, 7.4), mint, 1.2) }
        let point = look.0 * 6
        actor(g, .chomp, 18, look: look, at: t, happy: glad, hop: cheer(t, 6.9, 8.4), hands: t > 1.6 && t < 5.6 ? [(36 + point * 0.4, 42 + look.1 * 6)] : [])
    }

    // MARK: Rita lê um artigo maior do que ela

    private static func article(_ g: GraphicsContext, _ ink: SceneInk, _ t: Double) {
        let open = span(t, 0.3, 1) * (1 - span(t, 8.8, 9.4)), left = 45.0, wide = 62.0, tall = 45 * open, top = ground - 1 - tall
        var look = (0.7, -0.2)
        if open > 0.02 {
            var c = g; c.clip(to: Path(CGRect(x: 30, y: top - 2, width: 92, height: tall + 3)))
            box(c, left, top, wide, 46, 2.5, cream); rim(c, left, top, wide, 46, 2.5, ink); box(c, left, top, wide, 1.6, 1, sand)
            box(c, left + 6, top + 5, 34, 3, 1.5, hex(0x6B4A8E)); box(c, left + 6, top + 10, 20, 1.6, 0.8, sand)
            let rows = [50.0, 46, 50, 38]
            for (i, w) in rows.enumerated() {
                let y = top + 15.5 + Double(i) * 4.4, read = min(1, max(0, (t - 1.3 - Double(i) * 0.95) / 0.95))
                // As frases que importam ficam marcadas.
                if i == 1 || i == 3 { box(c, left + 5, y - 1.5, (w + 2) * read, 4.2, 1, lilac.opacity(0.75)) }
                box(c, left + 6, y, w, 1.3, 0.65, hex(0x8B7F6C).opacity(read > 0 ? 0.95 : 0.45))
                if read > 0, read < 1 { look = aim((26, 32), (left + 6 + w * read, y)); look.1 *= 1.3 }
            }
            // O gráfico do artigo: um batimento.
            let beat = Path { $0.addLines([(0, 0), (12, 0), (15, -2), (18, 0), (21, 0), (23, 3), (26, -7), (29, 4), (31, 0), (38, 0), (41, -2.4), (44, 0), (50, 0)].map { CGPoint(x: left + 6 + Double($0.0), y: top + 39 + Double($0.1)) }) }
            c.stroke(beat, with: .color(sand), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            let drawn = min(1, max(0, (t - 5.2) / 1.6)); if drawn > 0 { c.stroke(beat.trimmedPath(from: 0, to: drawn), with: .color(hex(0xC24D6A)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)) }
            if drawn > 0, drawn < 1 { look = aim((26, 32), (left + 6 + 50 * drawn, top + 39)) }
            box(g, left - 1.5, top - 1.6, wide + 3, 3, 1.5, grape)
        }
        actor(g, .rita, 20, look: look, at: t, hop: cheer(t, 7.1, 8.4), hands: open > 0.5 ? [(left, ground - 13)] : [])
    }

    // MARK: Ada abre o computador e programa

    private static func code(_ g: GraphicsContext, _ ink: SceneInk, _ t: Double) {
        let slide = pop(t, 0.2, 0.7), lid = pop(t, 0.8, 1.3) * (1 - span(t, 8.7, 9.1)), out = span(t, 9.1, 9.6)
        let left = mix(mix(130, 48, slide), 130, out), wide = 58.0, tall = 37 * max(0.03, lid), top = ground - 4 - tall, typing = t > 1.5 && t < 6.6
        var c = g; box(c, left, top, wide, tall, 3.5, teal); box(c, left + 2.4, top + 2.4, wide - 4.8, tall - 4.4, 2, deep)
        box(g, left - 4, ground - 4.4, wide + 8, 4, 2, hex(0x1E8C82)); box(g, left + wide / 2 - 6, ground - 4.4, 12, 1.4, 0.7, teal)
        if lid > 0.95 {
            c.clip(to: Path(roundedRect: CGRect(x: left + 2.4, y: top + 2.4, width: wide - 4.8, height: tall - 4.4), cornerRadius: 2))
            let done = span(t, 6.7, 7), x = left + 7, speed = 26.0
            let rows: [[(Double, Double, Color)]] = [[(0, 9, lilac), (11, 14, cream), (27, 6, teal)], [(5, 12, hex(0x6FD7F2)), (19, 18, cream)], [(5, 7, lilac), (14, 10, sun), (26, 12, cream)], [(10, 20, mint), (32, 6, cream)], [(5, 16, cream), (23, 8, hex(0x6FD7F2))], [(0, 6, lilac)]]
            var typed = max(0, t - 1.5) * speed, caret = (x, top + 7)
            for (i, row) in rows.enumerated() {
                let y = top + 7 + Double(i) * 4.7, end = row.last.map { $0.0 + $0.1 } ?? 0
                for part in row { box(faded(c, 1 - done), x + part.0, y, min(part.1, typed - part.0), 1.9, 0.95, part.2) }
                if typed > 0 { caret = (x + min(end, typed) + 1.5, y) }
                typed -= end
            }
            if done < 1, sin(t * 9) > -0.3 { box(c, caret.0, caret.1 - 0.9, 1.1, 3.6, 0.5, cream) }
            if done > 0 { disc(faded(c, done), left + wide / 2, top + tall / 2, 10.5 * pop(t, 6.7, 7.2), mint); tick(c, left + wide / 2 - 0.5, top + tall / 2, 2.4, (t - 7) / 0.35, deep, 2.2) }
        }
        let beat = typing ? sin(t * 21) : 0
        actor(g, .ada, 21, look: typing ? (0.95, 0.1 + sin(t * 1.3) * 0.35) : (0.8, 0), at: t, happy: t > 7 && t < 8.5, hop: cheer(t, 7, 8.5) + (typing ? abs(beat) * 0.35 : 0),
              hands: lid > 0.9 ? [(left - 6, ground - 6.5 - max(0, beat) * 2.4), (left, ground - 6 - max(0, -beat) * 2.4)] : [])
    }

    // MARK: Gantt baixa um quadro de agenda e confere

    private static func board(_ g: GraphicsContext, _ ink: SceneInk, _ t: Double) {
        let drop = pop(t, 0.3, 1) - span(t, 8.8, 9.4), left = 44.0, wide = 76.0, tall = 43.0, top = mix(-tall - 6, 3, drop), order = [0, 1, 2, 3, 5, 6, 8, 9]
        var look = (0.6, -0.8)
        func spot(_ i: Int) -> (Double, Double) { (left + 9.6 + Double(i % 5) * 14.2, top + 17.4 + Double(i / 5) * 10.6) }
        if drop > 0.01 {
            for x in [left + 14, left + wide - 14] { path(g, ink.ink.opacity(0.45), 0.9, [(x, -4), (x, top + 2)]) }
            box(g, left, top, wide, tall, 4, cream); rim(g, left, top, wide, tall, 4, ink); box(g, left, top, wide, 9.5, 4, hex(0x7C5FA6)); box(g, left, top + 5, wide, 4.5, 0, hex(0x7C5FA6))
            box(g, left + 6, top + 3.6, 22, 2.2, 1.1, cream.opacity(0.9)); for k in 0..<3 { disc(g, left + wide - 7 - Double(k) * 5, top + 4.7, 1.3, cream.opacity(0.7)) }
            let busy = [0: hex(0xA98AD6), 2: sun, 3: hex(0xA98AD6), 6: teal, 8: hex(0xA98AD6), 11: teal, 13: sun]
            for i in 0..<15 { let at = spot(i); box(g, at.0 - 5.8, at.1 - 3.9, 11.6, 7.8, 1.8, sand.opacity(0.55)); if let color = busy[i] { box(g, at.0 - 5.8, at.1 - 3.9, 11.6, 7.8, 1.8, color) } }
            for (k, i) in order.enumerated() {
                let start = 1.4 + Double(k) * 0.42; if t > start, t < start + 0.42 { look = aim((26, 30), spot(i)) }
                tick(g, spot(i).0, spot(i).1, 1.05, (t - start) / 0.25, coal, 1.4)
            }
            // Dois compromissos na mesma hora: ele leva um para a tarde livre.
            let a = spot(4), b = spot(12), move = span(t, 5.5, 6.4), x = mix(a.0, b.0, move), y = mix(a.1, b.1, move) - sin(move * .pi) * 5, shake = t > 4.9 && t < 5.5 ? sin(t * 50) * 0.9 : 0
            box(g, x - 5.8 + shake, y - 3.9, 11.6, 7.8, 1.8, move > 0.98 ? mint : hex(0xE8704F))
            if t > 4.8, t < 6.5 { look = aim((26, 30), (x, y)) }
            tick(g, x, y, 1.05, (t - 6.5) / 0.25, coal, 1.4)
        }
        let points = t > 1.3 && t < 6.6
        actor(g, .gantt, 20, look: look, at: t, happy: t > 7 && t < 8.4, hop: cheer(t, 7, 8.4), hands: points ? [(38 + look.0 * 3, 38 + look.1 * 7)] : [])
    }

    // MARK: Elinor faz as contas de cabeça

    private static func sums(_ g: GraphicsContext, _ ink: SceneInk, _ t: Double) {
        let signs = ["Σ", "x²", "%", "∫", "π", "√n", "ƒ(x)", "÷", "Δ"], from = (24.0, 22.0), meet = (88.0, 27.0), gather = span(t, 6.1, 6.7)
        for (i, sign) in signs.enumerated() {
            let born = 0.3 + Double(i) * 0.55, age = t - born
            guard age > 0, gather < 1 else { continue }
            // Os primeiros vão para o fundo, para ninguém passar por cima de ninguém.
            let rise = 1 - pow(1 - min(1, age / 1.1), 2.2), seat = i > 4 ? (108 - Double(i - 5) * 20, 36.0) : (112 - Double(i) * 16, 13.0)
            var x = mix(from.0, seat.0, rise), y = mix(from.1, seat.1, rise) - sin(rise * .pi) * 9 + sin(t * 2 + Double(i)) * 1.3
            x = mix(x, meet.0, gather); y = mix(y, meet.1, gather)
            let text = Text(verbatim: sign).font(.system(size: mix(5, 11.5, min(1, rise * 1.3)) * (1 - 0.5 * gather), weight: .medium, design: .serif)).foregroundStyle(i % 3 == 0 ? gold : ink.ink)
            var c = faded(g, min(1, age * 3) * (1 - span(gather, 0.8, 1))); c.translateBy(x: x, y: y); c.rotate(by: .radians(sin(t * 1.4 + Double(i) * 2) * 0.12)); c.draw(text, at: .zero, anchor: .center)
        }
        for k in 0..<3 where t > 0.4 && t < 5.8 { let q = (t * 0.9 + Double(k) / 3).truncatingRemainder(dividingBy: 1); disc(faded(g, (1 - q) * 0.6), from.0 + q * 11, from.1 - q * 8, 0.9 + q * 0.9, ink.ink) }
        // Tudo vira uma pedra só: a conta fechou.
        let gem = pop(t, 6.6, 7.1) * (1 - span(t, 9, 9.5))
        if gem > 0.02, t > 6.6 {
            var c = g; c.translateBy(x: meet.0, y: meet.1); c.rotate(by: .radians(0.12 + sin(t * 2) * 0.06)); c.scaleBy(x: gem * 1.15, y: gem * 1.15)
            func corner(_ i: Int, _ r: Double) -> CGPoint { let a = Double(i) * .pi / 3 - .pi / 2; return CGPoint(x: cos(a) * r, y: sin(a) * r) }
            for i in 0..<6 { c.fill(Path { $0.addLines([corner(i, 13), corner(i + 1, 13), corner(i + 1, 6.5), corner(i, 6.5)]); $0.closeSubpath() }, with: .color([hex(0xFFC04A), hex(0xE88F12), hex(0xC96F05), hex(0xD97F0A), hex(0xF0A02A), hex(0xFFD27A)][i])) }
            c.fill(Path { $0.addLines((0..<6).map { corner($0, 6.8) }); $0.closeSubpath() }, with: .color(hex(0xFFB632)))
            for k in 0..<6 { let a = Double(k) * .pi / 3 + 0.4, r = 17 + 3 * sin(t * 5 + Double(k)); star(faded(c, 0.4 + 0.5 * abs(sin(t * 3 + Double(k)))), cos(a) * r, sin(a) * r * 0.8, 2, gold) }
        }
        actor(g, .elinor, 20, look: (0.4 + 0.3 * sin(t), 0), at: t, happy: t > 7 && t < 8.6, hop: cheer(t, 7, 8.6))
    }

    // MARK: Toni abre um mapa e procura

    private static func map(_ g: GraphicsContext, _ ink: SceneInk, _ t: Double) {
        let left = 43.0, top = 5.0, wide = 77.0, tall = 43.0, open = span(t, 0.3, 1.3) * (1 - span(t, 8.7, 9.4)), panel = wide / 4, end = (left + 60, top + 14)
        var look = (0.8, -0.1)
        if open > 0.01 {
            // Quatro dobras, uma depois da outra.
            var c = g; c.clip(to: Path(CGRect(x: left - 1, y: 0, width: wide * open + 1, height: 54)))
            func fold(_ i: Int) -> Double { i % 2 == 0 ? 0 : 2.4 }
            let sheet = Path { p in p.addLines((0...4).map { CGPoint(x: left + Double($0) * panel, y: top + fold($0)) } + (0...4).reversed().map { CGPoint(x: left + Double($0) * panel, y: top + tall - 2.4 + fold($0)) }); p.closeSubpath() }
            c.fill(sheet, with: .color(cream)); c.stroke(sheet, with: .color(ink.ink.opacity(0.3)), lineWidth: 0.9); c.clip(to: sheet)
            c.fill(Path(ellipseIn: CGRect(x: left - 8, y: top - 8, width: 30, height: 22)), with: .color(hex(0xB9DDA6))); c.fill(Path(ellipseIn: CGRect(x: left + 46, y: top + 24, width: 40, height: 26)), with: .color(hex(0xB9DDA6)))
            c.stroke(Path { $0.move(to: CGPoint(x: left + 26, y: top - 4)); $0.addCurve(to: CGPoint(x: left + 40, y: top + 50), control1: CGPoint(x: left + 44, y: top + 14), control2: CGPoint(x: left + 20, y: top + 28)) }, with: .color(hex(0x8FC7E8)), lineWidth: 6)
            for (a, b) in [((0.0, 30.0), (77.0, 22.0)), ((14.0, 0.0), (20.0, 44.0)), ((54.0, 0.0), (50.0, 44.0)), ((0.0, 16.0), (77.0, 8.0))] { path(c, .white, 2.2, [(left + a.0, top + a.1), (left + b.0, top + b.1)]) }
            for i in stride(from: 1, to: 4, by: 1) { path(c, sand, 1, [(left + Double(i) * panel, top - 2), (left + Double(i) * panel, top + 48)]) }
            let route = Path { $0.move(to: CGPoint(x: left + 9, y: top + 35)); $0.addCurve(to: CGPoint(x: end.0, y: end.1), control1: CGPoint(x: left + 26, y: top + 14), control2: CGPoint(x: left + 42, y: top + 40)) }
            let drawn = span(t, 4.6, 6.2)
            if drawn > 0 { c.stroke(route.trimmedPath(from: 0, to: drawn), with: .color(grape), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [2.6, 3])); disc(c, left + 9, top + 35, 2.2, grape) }
        }
        if t > 1.5, t < 4.9 {
            // A lupa passa pelo mapa até achar.
            let stops = [(left + 16, top + 14), (left + 36, top + 31), (left + 64, top + 32), end], q = min(2.999, max(0, (t - 1.7) / 0.85)), i = Int(q), k = ease((q - Double(i)) * 1.5)
            let at = (mix(stops[i].0, stops[i + 1].0, k), mix(stops[i].1, stops[i + 1].1, k)); look = aim((26, 32), at)
            let c = faded(g, span(t, 1.5, 1.8) * (1 - span(t, 4.6, 4.9)))
            path(c, coal, 2.6, [(at.0 - 5, at.1 + 5.5), (at.0 - 9.5, at.1 + 10.5)]); disc(c, at.0, at.1, 7, .white.opacity(0.35)); ring(c, at.0, at.1, 7, coal, 1.9); ring(c, at.0, at.1, 4.6, .white.opacity(0.6), 0.8)
        }
        if t >= 4.9 { look = aim((26, 32), end) }
        if t > 6.1, t < 8.9 {
            let fall = pop(t, 6.1, 6.6), y = mix(end.1 - 30, end.1, fall); var c = faded(g, span(t, 6.1, 6.2) * (1 - span(t, 8.6, 8.9)))
            ring(faded(c, 1 - span(t, 6.6, 7.4)), end.0, end.1, 2 + 9 * span(t, 6.5, 7.4), hex(0xE8704F), 1); c.translateBy(x: end.0, y: y)
            c.fill(Path { $0.move(to: .zero); $0.addCurve(to: CGPoint(x: 0, y: -15), control1: CGPoint(x: -8, y: -8), control2: CGPoint(x: -7, y: -15)); $0.addCurve(to: .zero, control1: CGPoint(x: 7, y: -15), control2: CGPoint(x: 8, y: -8)) }, with: .color(hex(0xE8704F))); disc(c, 0, -9.6, 2.2, cream)
        }
        actor(g, .toni, 20, look: look, at: t, happy: t > 7 && t < 8.4, hop: cheer(t, 7, 8.4), hands: open > 0.3 ? [(left, 39)] : [])
    }

    // MARK: os bots, com três afazeres que se revezam

    private static func blocks(_ g: GraphicsContext, _ cast: SceneCast, _ tint: Color, _ ink: SceneInk, _ t: Double) {
        let away = span(t, 8.9, 9.5), seats = [(66.0, 0.0), (80.0, 0.0), (94.0, 0.0), (73.0, 1.0), (87.0, 1.0), (80.0, 2.0)]
        var look = (0.8, 0.1)
        for (i, seat) in seats.enumerated() {
            let start = 0.6 + Double(i) * 0.95, fly = span(t, start, start + 0.7), landed = t > start + 0.7
            guard t > start else { continue }
            let y = ground - 6.5 - seat.1 * 13, x = mix(38, seat.0, fly), high = mix(ground - 14, y, fly) - sin(fly * .pi) * 20, squash = landed ? 1 - 0.18 * max(0, 1 - (t - start - 0.7) * 6) : 1
            if !landed { look = aim((26, 32), (x, high)) }
            var c = faded(g, 1 - away); c.translateBy(x: x, y: high + 6 - 6 * squash); c.rotate(by: .radians((1 - fly) * -1.2)); c.scaleBy(x: 1, y: squash)
            box(c, -6.2, -6.2, 12.4, 12.4, 2.6, i % 2 == 0 ? tint : cream); rim(c, -6.2, -6.2, 12.4, 12.4, 2.6, ink); box(c, -3.6, -3.8, 7.2, 1.8, 0.9, .white.opacity(i % 2 == 0 ? 0.35 : 0.7))
        }
        let push = (t - 0.6).truncatingRemainder(dividingBy: 0.95), throwing = t > 0.6 && t < 5.7 && push < 0.35
        actor(g, cast, 20, look: look, at: t, happy: t > 7 && t < 8.5, hop: cheer(t, 7, 8.5), hands: t < 6.4 ? [(38, throwing ? 33 : 40)] : [])
    }

    private static func gears(_ g: GraphicsContext, _ cast: SceneCast, _ tint: Color, _ ink: SceneInk, _ t: Double) {
        // As engrenagens emperram; duas pancadas da chave e voltam a girar.
        let stuck = t > 2 && t < 5.4, turn = t < 2 ? t : t < 5.4 ? 2 + sin(t * 34) * 0.025 : 2 + (t - 5.4) * 1.7, show = pop(t, 0.2, 0.7) * (1 - span(t, 9, 9.5))
        func gear(_ x: Double, _ y: Double, _ r: Double, _ teeth: Int, _ angle: Double, _ color: Color) {
            var c = g; c.translateBy(x: x, y: y); c.scaleBy(x: max(0.01, show), y: max(0.01, show)); c.rotate(by: .radians(angle))
            for k in 0..<teeth { var d = c; d.rotate(by: .radians(Double(k) * 2 * .pi / Double(teeth))); box(d, -2.3, -r - 3.2, 4.6, 6, 1.2, color) }
            disc(c, 0, 0, r, color); disc(c, 0, 0, r * 0.42, ink.card); ring(c, 0, 0, r * 0.7, .white.opacity(0.25), 1.2)
        }
        gear(72, 31, 14, 10, turn, tint); gear(98, 21, 9, 7, -turn * 10 / 7 + 0.2, hex(0x8B8D99))
        let blow = max(strike(t, 3.2), strike(t, 4.3))
        if t > 2.4, t < 5.6 {
            var c = faded(g, span(t, 2.4, 2.7) * (1 - span(t, 5.3, 5.6))); c.translateBy(x: 41, y: 40); c.rotate(by: .radians(0.35 - blow * 1.3))
            box(c, 0, -1.7, 17, 3.4, 1.7, hex(0xB9BBC6)); ring(c, 19, 0, 3.4, hex(0xB9BBC6), 2.4)
            for hit in [3.2, 4.3] where t > hit && t < hit + 0.35 { sparks(g, t - hit) }
        }
        actor(g, cast, 20, look: stuck ? (0.9, 0.2) : (0.8, sin(t * 1.5) * 0.4), at: t, happy: t > 6 && t < 8.4, hop: cheer(t, 6, 8.2), hands: t > 2.4 && t < 5.6 ? [(41, 40)] : [])
    }

    /// A chave sobe e bate, no instante `hit`.
    private static func strike(_ t: Double, _ hit: Double) -> Double {
        guard t > hit - 0.5, t < hit + 0.3 else { return 0 }
        return span(t, hit - 0.5, hit - 0.15) * (1 - span(t, hit - 0.12, hit))
    }
    private static func sparks(_ g: GraphicsContext, _ age: Double) {
        let c = faded(g, 1 - age / 0.35), near = 4 + 16 * age
        for k in 0..<5 {
            let a = Double(k) * 0.6 - 2.6, dx = cos(a), dy = sin(a)
            path(c, gold, 1.3, [(61 + dx * near, 38 + dy * near), (61 + dx * (near + 3), 38 + dy * (near + 3))])
        }
    }

    private static func checklist(_ g: GraphicsContext, _ cast: SceneCast, _ tint: Color, _ ink: SceneInk, _ t: Double) {
        let rise = pop(t, 0.2, 0.8) - span(t, 8.9, 9.5), left = 50.0, wide = 50.0, top = mix(58, 5, rise)
        var under = g; under.clip(to: Path(CGRect(x: 0, y: 0, width: 124, height: ground)))
        var look = (0.8, 0.0), tip: (Double, Double)?
        box(under, left, top, wide, 46, 4, tint); box(under, left + 3, top + 4, wide - 6, 39, 2.5, cream); box(under, left + wide / 2 - 8, top - 2, 16, 6, 2.4, hex(0x8B8D99))
        for (i, w) in [27.0, 22, 29, 18].enumerated() {
            let y = top + 12 + Double(i) * 8, start = 1 + Double(i) * 1.35, part = min(1, max(0, (t - start) / 0.85))
            ring(under, left + 9.5, y, 2.5, hex(0xA79C88), 1); box(under, left + 15.5, y - 0.9, w * part, 1.9, 0.9, hex(0x6E6456))
            if part > 0, part < 1 { tip = (left + 15.5 + w * part, y) } else if t > start + 0.85, t < start + 1.35 { tip = (left + 9.5, y) }
            if t > start + 0.9 { disc(under, left + 9.5, y, 2.9 * pop(t, start + 0.9, start + 1.2), tint); tick(under, left + 9.4, y, 0.7, (t - start - 1) / 0.2, cream, 1.1) }
        }
        if let tip {
            look = aim((26, 32), tip)
            var c = g; c.translateBy(x: tip.0, y: tip.1); c.rotate(by: .radians(0.75 + sin(t * 24) * 0.06))
            c.fill(Path { $0.addLines([CGPoint(x: 0, y: 0), CGPoint(x: -2, y: -5), CGPoint(x: 2, y: -5)]); $0.closeSubpath() }, with: .color(coal)); box(c, -2, -20, 4, 15, 1, sun); box(c, -2, -22.5, 4, 3, 1, hex(0xE58A8A))
        }
        actor(g, cast, 20, look: look, at: t, happy: t > 6.8 && t < 8.4, hop: cheer(t, 6.8, 8.4), hands: rise > 0.8 ? [(left - 1, 40)] : [])
    }
}
