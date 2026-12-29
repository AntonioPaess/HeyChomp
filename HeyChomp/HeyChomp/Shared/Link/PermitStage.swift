import Observation
import SwiftUI

/// As cores que cada aparelho empresta para as cenas.
struct SceneInk {
    var ink: Color, muted: Color, card: Color, accent: Color, onAccent: Color
}

/// A resposta de um cartão: a cena anda e só então o pedido é respondido, uma vez só, mesmo se a tela fechar no meio.
@MainActor @Observable final class PermitReply {
    static let length = 1.0
    private(set) var since: Date?
    private(set) var allowed = false
    @ObservationIgnored private var act: (() -> Void)?
    var isAnswered: Bool { since != nil }

    func answer(_ allow: Bool, calm: Bool, _ act: @escaping () -> Void) {
        guard since == nil else { return }
        allowed = allow; since = .now; self.act = act
        if calm { deliver(); return }
        Task { try? await Task.sleep(for: .seconds(Self.length + 0.15)); deliver() }
    }
    func deliver() { let act = act; self.act = nil; act?() }
}

/// O desenho do pedido, com quem pediu ao lado. Permitir faz a coisa acontecer; negar a faz voltar.
struct PermitStage<Actor: View>: View {
    static var height: CGFloat { 104 }
    let scene: PermitScene
    let reply: PermitReply
    let ink: SceneInk
    let calm: Bool
    @ViewBuilder let actor: () -> Actor

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { time in
            let elapsed = reply.since.map { calm ? 1 : time.date.timeIntervalSince($0) / PermitReply.length } ?? 0
            Canvas { g, size in
                SceneBrush.permit(g, scene, size: size, ink: ink, now: calm ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000),
                                  yes: reply.allowed ? SceneBrush.ease(elapsed) : 0, no: reply.isAnswered && !reply.allowed ? SceneBrush.ease(elapsed) : 0)
            }
        }
        .overlay(alignment: .bottomLeading) { actor().frame(width: 84, height: 84, alignment: .bottom) }
        .frame(height: Self.height).frame(maxWidth: 520, alignment: .leading).clipped()
        .accessibilityHidden(true)
    }
}

/// Uma cena curta que, de vez em quando, toma o lugar de "Chomp · pensando". Rara de propósito: a graça é não esperar por ela.
enum WaitSkit: Equatable {
    /// Ele corta a palavra. / Ele desafia a Elinor, e perde.
    case cut, duel
    static let delay = 3.0, length = 4.4
    /// Cerca de uma em cada seis esperas, sempre a mesma para a mesma espera: a tela que se redesenha não sorteia de novo.
    static func pick(_ since: Date) -> WaitSkit? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "skit") { case "cut": return .cut; case "duel": return .duel; default: break }
        #endif
        var seed = UInt64(bitPattern: Int64(since.timeIntervalSinceReferenceDate * 10)) &* 0x9E37_79B9_7F4A_7C15
        seed = (seed ^ (seed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        seed = (seed ^ (seed >> 27)) &* 0x94D0_49BB_1331_11EB
        seed ^= seed >> 31
        return seed % 6 == 0 ? (seed / 6 % 2 == 0 ? .cut : .duel) : nil
    }
}

/// A linha de espera do Chomp. Com Reduzir Movimento, é só a linha.
struct WaitSkitLine<Line: View, Chomp: View, Elinor: View>: View {
    let since: Date
    let word: String
    let ink: SceneInk
    let calm: Bool
    @ViewBuilder let line: () -> Line
    @ViewBuilder let chomp: () -> Chomp
    @ViewBuilder let elinor: () -> Elinor
    @State private var playing: (skit: WaitSkit, from: Date)?

    var body: some View {
        ZStack(alignment: .leading) {
            line().opacity(playing == nil ? 1 : 0)
            if let playing {
                TimelineView(.animation(minimumInterval: 1 / 30)) { time in
                    Canvas { g, size in
                        SceneBrush.skit(g, playing.skit, word: word, size: size, ink: ink, at: time.date.timeIntervalSince(playing.from), chomp: g.resolveSymbol(id: 0), elinor: g.resolveSymbol(id: 1))
                    } symbols: {
                        chomp().frame(width: 72, height: 72, alignment: .bottom).tag(0)
                        elinor().frame(width: 72, height: 72, alignment: .bottom).tag(1)
                    }
                }
                .frame(width: 190, height: 34).transition(.opacity).accessibilityHidden(true)
            }
        }
        .frame(minHeight: 34, alignment: .leading)
        .task(id: since) {
            playing = nil
            guard !calm, let skit = WaitSkit.pick(since) else { return }
            let wait = since.timeIntervalSinceNow + WaitSkit.delay
            guard wait > 0, (try? await Task.sleep(for: .seconds(wait))) != nil else { return }
            withAnimation(.easeInOut(duration: 0.2)) { playing = (skit, .now) }
            guard (try? await Task.sleep(for: .seconds(WaitSkit.length))) != nil else { return }
            withAnimation(.easeInOut(duration: 0.3)) { playing = nil }
        }
    }
}

enum SceneBrush {
    static func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
    static func span(_ t: Double, _ a: Double, _ b: Double) -> Double { ease((t - a) / (b - a)) }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    private static func fade(_ g: GraphicsContext, _ alpha: Double) -> GraphicsContext { var copy = g; copy.opacity *= max(0, alpha); return copy }
    private static func line(_ g: GraphicsContext, _ points: [CGPoint], _ color: Color, _ width: Double) {
        g.stroke(Path { $0.addLines(points) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
    private static func dot(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ color: Color) { if r > 0 { g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color)) } }
    private static func label(_ g: GraphicsContext, _ text: String, _ x: Double, _ y: Double, _ size: Double = 11, _ color: Color, _ weight: Font.Weight = .regular, limit: Int = 26) {
        guard !text.isEmpty else { return }
        let shown = text.count > limit ? text.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : text
        g.draw(Text(verbatim: shown).font(.system(size: size, weight: weight).monospacedDigit()).foregroundStyle(color), at: CGPoint(x: x, y: y), anchor: .center)
    }
    private static func paper(_ g: GraphicsContext, _ x: Double, _ y: Double, _ k: Double, _ turn: Double, _ ink: SceneInk, _ color: Color) {
        guard k > 0.02 else { return }
        var c = g; c.translateBy(x: x, y: y); c.rotate(by: .radians(turn)); c.scaleBy(x: k, y: k)
        let sheet = Path { $0.addLines([CGPoint(x: -11, y: -14), CGPoint(x: 5, y: -14), CGPoint(x: 11, y: -8), CGPoint(x: 11, y: 14), CGPoint(x: -11, y: 14)]); $0.closeSubpath() }
        c.fill(sheet, with: .color(ink.card)); c.stroke(sheet, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        for i in 0..<3 { line(c, [CGPoint(x: -6, y: -4 + Double(i) * 6), CGPoint(x: i == 2 ? 1 : 6, y: -4 + Double(i) * 6)], color.opacity(0.55), 1.4) }
    }

    /// O chão da cena vai de `left` a `right`; quem pediu fica à esquerda, fora dela.
    static func permit(_ g: GraphicsContext, _ scene: PermitScene, size: CGSize, ink: SceneInk, now t: Double, yes p: Double, no n: Double) {
        let left = 104.0, right = max(left + 140, size.width - 18), wide = right - left
        switch scene.shape {
        case .hole: hole(g, scene, left, wide, ink, t, p, n)
        case .day: day(g, scene, left, wide, ink, t, p, n)
        case .plane: plane(g, scene, left, wide, ink, t, p, n)
        case .coin: coin(g, scene, left, wide, ink, t, p, n)
        case .branch: branch(g, scene, left, wide, ink, t, p, n)
        case .ring: ring(g, scene, left, wide, ink, t, p, n)
        case .gate: gate(g, scene, left, wide, ink, t, p, n)
        }
    }

    private static func hole(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        let x = left + wide * 0.56, y = 44.0, r = 19 + 2.5 * sin(p * .pi) - 19 * n
        blackHole(g, x, y, r, now: t)
        let a = 2.6 + t * 0.55 + p * p * 9 - n * 2, far = mix(mix(min(92, wide * 0.36), 0, p), 150, n)
        paper(fade(g, 1 - n * 0.4), x + cos(a) * far, y + sin(a) * far * 0.4, mix(0.95, 0, p * p), a * 0.3 * (1 - n), ink, ink.ink)
        label(fade(g, 1 - p), s.name, x, 94, 11, ink.muted)
    }

    private static func day(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        guard let start = s.start else { return gate(g, s, left, wide, ink, t, p, n) }
        let time = Calendar.current.dateComponents([.hour, .minute], from: start), at = Double(time.hour ?? 0) + Double(time.minute ?? 0) / 60
        // No cartão estreito a régua mostra menos horas, para o nome caber na caixa.
        let hours = wide < 270 ? 3 : 5, first = min(Double(24 - hours), max(0, floor(at) - 1)), unit = wide / Double(hours), base = 80.0
        line(g, [CGPoint(x: left, y: base), CGPoint(x: left + wide, y: base)], ink.ink.opacity(0.5), 1.6)
        for i in 0...hours {
            let x = left + unit * Double(i)
            line(g, [CGPoint(x: x, y: base), CGPoint(x: x, y: base + 5)], ink.ink.opacity(0.5), 1.4); label(g, "\(Int(first) + i)h", x, base + 15, 10.5, ink.muted)
        }
        let long = min(Double(s.minutes ?? 60) / 60, first + Double(hours) - at), box = max(unit * 0.5, unit * long - 4)
        let sway = sin(t * 1.7) * 4 * (1 - p), y = mix(mix(22, base - 27, p), -40, n), x = left + (at - first) * unit + 2 + sway, mid = x + box / 2, lift = max(0, p - 0.8) * 5
        if lift < 1 {
            let c = fade(g, 1 - lift)
            line(c, [CGPoint(x: mid - sway, y: -2), CGPoint(x: mid, y: y - 9)], ink.ink.opacity(0.7), 1.4)
            line(c, [CGPoint(x: mid - box * 0.3, y: y), CGPoint(x: mid, y: y - 9), CGPoint(x: mid + box * 0.3, y: y)], ink.ink.opacity(0.7), 1.4)
        }
        let shape = Path(roundedRect: CGRect(x: x, y: y, width: box, height: 24), cornerRadius: 7, style: .continuous)
        g.fill(shape, with: .color(ink.card)); g.fill(shape, with: .color(ink.accent.opacity(p))); g.stroke(shape, with: .color(ink.accent), lineWidth: 1.6)
        label(g, s.name, mid, y + 12, 11.5, p > 0.5 ? ink.onAccent : ink.ink, .medium, limit: max(3, Int(box / 6.8)))
    }

    private static func plane(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        let a = CGPoint(x: left + 6, y: 74), b = CGPoint(x: left + wide - 34, y: 52), top = CGPoint(x: (a.x + b.x) / 2, y: -30)
        let route = Path { $0.move(to: a); $0.addQuadCurve(to: b, control: top) }
        fade(g, 1 - n).stroke(route, with: .color(ink.ink.opacity(0.45)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3, 5]))
        if p > 0 { g.stroke(route.trimmedPath(from: 0, to: p), with: .color(ink.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round)) }
        dot(g, b.x, b.y, 19, ink.ink.opacity(0.12)); label(g, String(s.name.first { $0.isLetter } ?? "•").uppercased(), b.x, b.y, 15, ink.ink, .medium)
        if p >= 1 { g.stroke(Path(ellipseIn: CGRect(x: b.x - 22, y: b.y - 22, width: 44, height: 44)), with: .color(ink.accent), lineWidth: 1.8) }
        label(g, s.name, min(b.x, left + wide - 60), 84, 11, ink.muted, limit: 20)
        guard p < 1 else { return }
        let q = max(0.06 + 0.012 * sin(t * 2.4), p), x = (1 - q) * (1 - q) * a.x + 2 * (1 - q) * q * top.x + q * q * b.x, y = (1 - q) * (1 - q) * a.y + 2 * (1 - q) * q * top.y + q * q * b.y
        var c = fade(g, 1 - n * 0.75); c.translateBy(x: x, y: y + n * 14)
        c.rotate(by: .radians(atan2(2 * (1 - q) * (top.y - a.y) + 2 * q * (b.y - top.y), 2 * (1 - q) * (top.x - a.x) + 2 * q * (b.x - top.x)) + n * 1.3))
        c.fill(Path { $0.addLines([CGPoint(x: 15, y: 0), CGPoint(x: -12, y: -10), CGPoint(x: -6, y: 0), CGPoint(x: -12, y: 10)]); $0.closeSubpath() }, with: .color(ink.ink))
        line(c, [CGPoint(x: -6, y: 0), CGPoint(x: 15, y: 0)], ink.card, 1.2)
    }

    private static func coin(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        func disc(_ x: Double, _ y: Double, _ color: Color, _ fill: Color) {
            let top = Path(ellipseIn: CGRect(x: x - 20, y: y - 6, width: 40, height: 12))
            let side = Path { $0.move(to: CGPoint(x: x - 20, y: y)); $0.addLine(to: CGPoint(x: x - 20, y: y + 6)); $0.addCurve(to: CGPoint(x: x + 20, y: y + 6), control1: CGPoint(x: x - 20, y: y + 14), control2: CGPoint(x: x + 20, y: y + 14)); $0.addLine(to: CGPoint(x: x + 20, y: y)) }
            g.fill(side, with: .color(ink.card)); g.fill(side, with: .color(fill)); g.stroke(side, with: .color(color), lineWidth: 1.4)
            g.fill(top, with: .color(ink.card)); g.fill(top, with: .color(fill)); g.stroke(top, with: .color(color), lineWidth: 1.4)
        }
        let from = left + wide * 0.22, to = left + wide * 0.72, ground = 74.0, grey = ink.ink.opacity(0.6)
        for i in 0..<4 { disc(from, ground - Double(i) * 8, grey, .clear) }
        line(g, [CGPoint(x: to - 34, y: ground + 13), CGPoint(x: to + 34, y: ground + 13)], ink.ink.opacity(0.4), 1.6)
        let rest = mix(ground - 46 + sin(t * 2) * 2.5, ground - 32, n)
        disc(mix(from, to, p), mix(rest, ground, p) - sin(p * .pi) * 24, n >= 1 ? grey : ink.accent, ink.accent.opacity(0.35 * p))
        label(g, s.name, to, 96, 11, ink.muted, limit: 24)
    }

    private static func branch(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        let main = 80.0, up = 36.0
        func x(_ part: Double) -> Double { left + wide * part }
        line(g, [CGPoint(x: x(0), y: main), CGPoint(x: x(1), y: main)], ink.ink.opacity(0.55), 2)
        let side = Path { $0.move(to: CGPoint(x: x(0.16), y: main)); $0.addCurve(to: CGPoint(x: x(0.34), y: up), control1: CGPoint(x: x(0.26), y: main), control2: CGPoint(x: x(0.24), y: up)); $0.addLine(to: CGPoint(x: x(0.6), y: up)) }
        let join = Path { $0.move(to: CGPoint(x: x(0.6), y: up)); $0.addCurve(to: CGPoint(x: x(0.82), y: main), control1: CGPoint(x: x(0.72), y: up), control2: CGPoint(x: x(0.7), y: main)) }
        g.stroke(side, with: .color(ink.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        fade(g, 1 - n).stroke(join, with: .color(ink.accent.opacity(0.7)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
        if p > 0 { g.stroke(join.trimmedPath(from: 0, to: p), with: .color(ink.accent), style: StrokeStyle(lineWidth: 2.4, lineCap: .round)) }
        for part in [0.06, 0.16, 0.46] { dot(g, x(part), main, 6, ink.card); dot(g, x(part), main, 4, ink.ink) }
        for part in [0.36, 0.48, 0.6] { dot(g, x(part), up, 6.5, ink.card); dot(g, x(part), up, 4.5, ink.accent) }
        label(g, s.name, x(0.48), up - 19, 11, ink.muted, limit: 30)
        let beat = 7 * (1 + 0.15 * sin(t * 3) * (1 - p)) * (1 - n)
        dot(g, x(0.82), main, beat + 2, ink.card)
        if beat > 0.5 { g.stroke(Path(ellipseIn: CGRect(x: x(0.82) - beat, y: main - beat, width: beat * 2, height: beat * 2)), with: .color(ink.accent), lineWidth: 1.8) }
        if p >= 1 { dot(g, x(0.82), main, 7, ink.accent) }
    }

    private static func ring(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        let cx = left + wide / 2, cy = 52.0, r = (39 + 2 * sin(t * 2)) * (1 - 0.35 * n)
        let wave = Path { path in
            for i in 0...140 {
                let x = left + wide * Double(i) / 140, calm = sin(x * 0.045 - t * 1.6) * 6, busy = sin(x * 0.32 - t * 9) * 11 * (0.55 + 0.45 * sin(x * 0.07 + t * 2))
                let point = CGPoint(x: x, y: cy + mix(busy, calm, p)); if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        g.stroke(wave, with: .color(p >= 1 ? ink.accent : ink.ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        let round = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        g.fill(round, with: .color(ink.card)); g.stroke(round, with: .color(ink.ink.opacity(0.16)), lineWidth: 5)
        if p > 0 { g.stroke(Path { $0.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * p), clockwise: false) }, with: .color(ink.accent), style: StrokeStyle(lineWidth: 5, lineCap: .round)) }
        if let minutes = s.minutes { label(g, minutes % 60 == 0 && minutes > 0 ? "\(minutes / 60) h" : "\(minutes) min", cx, cy, 16, ink.ink, .medium) }
    }

    private static func gate(_ g: GraphicsContext, _ s: PermitScene, _ left: Double, _ wide: Double, _ ink: SceneInk, _ t: Double, _ p: Double, _ n: Double) {
        let y = 46.0, door = left + wide * 0.56
        line(g, [CGPoint(x: left, y: y), CGPoint(x: left + wide, y: y)], ink.ink.opacity(0.16), 1.6)
        paper(fade(g, 1 - n * 0.5), mix(mix(door - 34 + sin(t * 2.2) * 1.8, left + wide - 26, span(p, 0.25, 1)), left + 12, n), y, 1, 0, ink, p >= 1 ? ink.accent : ink.ink)
        let open = span(p, 0, 0.35) * 28, color = p > 0 ? ink.accent : ink.ink.opacity(0.8)
        line(g, [CGPoint(x: door, y: 8), CGPoint(x: door, y: y - 3 - open)], color, 3); line(g, [CGPoint(x: door, y: y + 3 + open), CGPoint(x: door, y: 84)], color, 3)
        label(g, s.name, door, 96, 11, ink.muted, limit: 34)
    }

    // MARK: as cenas pequenas da espera

    static func skit(_ g: GraphicsContext, _ skit: WaitSkit, word: String, size: CGSize, ink: SceneInk, at t: Double, chomp: GraphicsContext.ResolvedSymbol?, elinor: GraphicsContext.ResolvedSymbol?) {
        let ground = size.height - 2
        switch skit {
        case .cut:
            let words = g.resolve(Text(verbatim: word).font(.system(size: 13)).foregroundStyle(ink.muted)), wide = words.measure(in: CGSize(width: 130, height: 30)).width
            let left = 48.0, mid = left + wide / 2, y = ground - 11, dash = span(t, 1.5, 1.66), apart = span(t, 1.95, 2.8)
            for half in t < 1.66 ? [0.0] : [0.0, 1] where apart < 1 {
                let way = half == 0 ? -1.0 : 1
                var c = fade(g, 1 - apart)
                if t >= 1.66 {
                    c.translateBy(x: way * apart * 7, y: way * apart * 8)
                    c.clip(to: Path { $0.addLines([CGPoint(x: mid - 90, y: y + 14), CGPoint(x: mid + 90, y: y - 14), CGPoint(x: mid + 90, y: half == 0 ? -200 : 200), CGPoint(x: mid - 90, y: half == 0 ? -200 : 200)]); $0.closeSubpath() })
                }
                c.draw(words, at: CGPoint(x: mid, y: y), anchor: .center)
            }
            let x = mix(mix(-16, 18, span(t, 0, 0.5)), left + wide + 24, dash)
            if t > 1.5, t < 2.1 { line(fade(g, 1 - span(t, 1.75, 2.1)), [CGPoint(x: 26, y: y + 9), CGPoint(x: mix(26, left + wide + 14, dash), y: mix(y + 9, y - 9, dash))], ink.ink, 1.4) }
            fighter(g, chomp, x, ground, ink, t, sword: mix(-1.15, 0.45, dash), drawn: 1 - span(t, 2.7, 3.1), hop: t > 3.2 ? abs(sin((t - 3.2) * 6)) * 3 * (1 - span(t, 3.9, 4.3)) : 0)
        case .duel:
            let her = 128.0, dash = span(t, 1.4, 1.58), hit = 1.72, flung = span(t, hit, 2.25)
            let x = mix(mix(mix(-16, 18, span(t, 0, 0.5)), her - 26, dash), 24, flung)
            // Ela espera de olhos fechados e resolve com uma moeda só.
            let jump = span(t, 1.5, 1.66) * (1 - span(t, 1.72, 1.95)) * 9 + (t > 2.6 ? abs(sin((t - 2.6) * 6)) * 3 * (1 - span(t, 3.9, 4.3)) : 0)
            figure(g, elinor, mix(size.width + 16, her, span(t, 0.2, 0.7)), ground - jump, turn: -0.25 * span(t, 1.5, 1.66) * (1 - span(t, 1.72, 1.95)))
            if t > 1.45, t < 2.5 {
                let coin = CGPoint(x: mix(her - 6, her - 19, span(t, 1.6, hit)), y: mix(ground - 27, ground - 20, span(t, 1.6, hit)) + span(t, 1.9, 2.4) * 20), c = fade(g, span(t, 1.45, 1.55) * (1 - span(t, 2.2, 2.5)))
                dot(c, coin.x, coin.y, 4.6, amber); dot(c, coin.x, coin.y, 2.6, cream)
            }
            if t > hit, t < 2.1 {
                for k in 0..<6 { let a = Double(k) * .pi / 3, near = 5 + 6 * span(t, hit, 2), c = fade(g, 1 - span(t, 1.85, 2.1)); line(c, [CGPoint(x: her - 26 + cos(a) * near, y: ground - 18 + sin(a) * near), CGPoint(x: her - 26 + cos(a) * (near + 4), y: ground - 18 + sin(a) * (near + 4))], ink.ink, 1.4) }
            }
            if t < hit { fighter(g, chomp, x, ground, ink, t, sword: mix(-1.15, 0.2, dash), drawn: 1, hop: 0) } else {
                // Voa, cai de costas e vê estrelas. A espada fica fincada no caminho.
                figure(g, chomp, x, ground - sin(flung * .pi) * 13, turn: -(2 * .pi + .pi / 2) * flung, low: flung, band: ink.accent)
                let stuck = CGPoint(x: 74, y: ground - 1), fly = span(t, hit, 2.15)
                var c = g; c.translateBy(x: mix(her - 20, stuck.x, fly), y: mix(ground - 14, stuck.y, fly) - sin(fly * .pi) * 10); c.rotate(by: .radians(mix(0.2, -.pi / 2 + 0.2 - 2 * .pi, fly) + (t > 2.15 ? sin(t * 26) * 0.12 * (1 - span(t, 2.15, 2.8)) : 0)))
                line(c, [CGPoint(x: 0, y: 0), CGPoint(x: 13, y: 0)], ink.ink, 1.4); line(c, [CGPoint(x: 14, y: -2.4), CGPoint(x: 14, y: 2.4)], ink.ink, 1.3); line(c, [CGPoint(x: 15, y: 0), CGPoint(x: 19, y: 0)], ink.muted, 2.2)
                if t > 2.25 { for k in 0..<3 { let a = t * 5 + Double(k) * 2 * .pi / 3; dot(fade(g, span(t, 2.25, 2.45)), 12 + cos(a) * 10, ground - 25 + sin(a) * 2.6, 1.5, amber) } }
            }
        }
    }
    /// Um personagem de 28 pontos, girando em torno do próprio meio.
    private static func figure(_ g: GraphicsContext, _ actor: GraphicsContext.ResolvedSymbol?, _ x: Double, _ ground: Double, turn: Double = 0, low: Double = 0, band: Color? = nil) {
        var c = g; c.translateBy(x: x, y: ground - 13 + low * 3); c.rotate(by: .radians(turn))
        if let actor { var body = c; body.translateBy(x: 0, y: 13); body.scaleBy(x: 28 / 72, y: 28 / 72); body.draw(actor, at: .zero, anchor: .bottom) }
        if let band { line(c, [CGPoint(x: -7.4, y: -1.4), CGPoint(x: 8, y: -1.4)], band, 1.8) }
    }
    private static func fighter(_ g: GraphicsContext, _ actor: GraphicsContext.ResolvedSymbol?, _ x: Double, _ ground: Double, _ ink: SceneInk, _ t: Double, sword: Double, drawn: Double, hop: Double) {
        var blade = fade(g, drawn); blade.translateBy(x: x + 9, y: ground - 8 - hop); blade.rotate(by: .radians(sword - 0.08 * sin(t * 4)))
        line(blade, [CGPoint(x: -2, y: 0), CGPoint(x: 3, y: 0)], ink.muted, 2.2); line(blade, [CGPoint(x: 4, y: -2.4), CGPoint(x: 4, y: 2.4)], ink.ink, 1.3)
        blade.stroke(Path { $0.move(to: CGPoint(x: 5, y: 0)); $0.addQuadCurve(to: CGPoint(x: 23, y: -2.6), control: CGPoint(x: 14, y: 0.4)) }, with: .color(ink.ink), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        figure(g, actor, x, ground - hop, band: ink.accent)
        for k in [0.0, 1] {
            g.stroke(Path { $0.move(to: CGPoint(x: x - 7.4, y: ground - 14.4 - hop)); $0.addQuadCurve(to: CGPoint(x: x - 14, y: ground - 12 - hop + k * 3 + sin(t * 6)), control: CGPoint(x: x - 11, y: ground - 16 - hop + k * 2)) }, with: .color(ink.accent), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    // MARK: o buraco negro, o mesmo da aula em tamanho de cartão

    private static let cream = Color(.sRGB, red: 1, green: 223 / 255, blue: 174 / 255), amber = Color(.sRGB, red: 240 / 255, green: 176 / 255, blue: 74 / 255), ember = Color(.sRGB, red: 200 / 255, green: 86 / 255, blue: 47 / 255)
    private static func noise(_ n: Double) -> Double { let v = sin(n * 127.1 + 311.7) * 43758.5453; return v - v.rounded(.down) }
    static func blackHole(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, now: Double) {
        guard r > 1 else { return }
        g.fill(Path(ellipseIn: CGRect(x: x - r * 2.7, y: y - r * 2.7, width: r * 5.4, height: r * 5.4)),
               with: .radialGradient(Gradient(colors: [amber.opacity(0.36), amber.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: r * 0.9, endRadius: r * 2.7))
        disk(g, x, y, r, now, front: false); dot(g, x, y, r, .black)
        g.stroke(Path(ellipseIn: CGRect(x: x - r * 1.09, y: y - r * 1.09, width: r * 2.18, height: r * 2.18)), with: .color(cream), lineWidth: r * 0.07)
        disk(g, x, y, r, now, front: true)
    }
    private static func disk(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ now: Double, front: Bool) {
        var bands = [Path](repeating: Path(), count: 6)
        for i in 0..<240 {
            let far = 1.45 + pow(noise(Double(i)), 1.4) * 1.65, angle = noise(Double(i + 900)) * 2 * .pi + now * 1.9 / pow(far, 1.5)
            guard (sin(angle) > 0) == front else { continue }
            let heat = 1 - (far - 1.45) / 1.65, band = min(5, Int(heat * 6)), arc = 0.1 + 0.05 * heat
            for step in 0...3 {
                let a = angle - arc + arc * Double(step) / 3, point = CGPoint(x: x + cos(a) * r * far, y: y + sin(a) * r * far * 0.25)
                if step == 0 { bands[band].move(to: point) } else { bands[band].addLine(to: point) }
            }
        }
        for (band, path) in bands.enumerated() {
            let heat = (Double(band) + 0.5) / 6
            fade(g, 0.3 + 0.65 * heat).stroke(path, with: .color(heat > 0.72 ? cream : heat > 0.35 ? amber : ember), lineWidth: r * (0.02 + 0.034 * heat))
        }
    }
}
