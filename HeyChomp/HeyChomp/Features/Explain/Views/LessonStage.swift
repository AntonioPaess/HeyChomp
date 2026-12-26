import SwiftUI

/// Onde a aula acontece: a tela inteira, em medidas de 1280 de largura, com o notch de verdade.
struct LessonSpace: Equatable {
    let screen: CGSize
    let notchWidth: Double, notchHeight: Double
    /// Quanto cada medida do desenho cresce na tela.
    var scale: Double { min(1.6, max(0.8, min(screen.width / 1280, screen.height / 720))) }
    var width: Double { screen.width / scale }
    var height: Double { screen.height / scale }
    var drawer: CGRect { CGRect(x: width - 372, y: max(44, notchHeight / scale + 12), width: 360, height: height - max(44, notchHeight / scale + 12) - 14) }
    /// O xis no topo da gaveta, em pontos da tela.
    var closeButton: CGRect {
        let d = drawer
        return CGRect(x: (d.maxX - 42) * scale, y: (d.minY + 5) * scale, width: 40 * scale, height: 40 * scale)
    }
}

/// O filme da aula: tudo depende só do tempo, menos a faísca, que persegue o traço.
@MainActor final class LessonStage {
    let lesson: Lesson, space: LessonSpace, english: Bool, beats: [LessonBeat], length: Double
    private let spoken: [Double]
    /// A mesa e a gaveta, em ladrilhos. Sem eles, o buraco suga só o fundo escuro.
    private(set) var tiles: [Image] = []
    static let columns = 20, rows = 12
    private var pen: CGPoint?, trail: [CGPoint] = [], last = -1.0
    private let layout: [(part: LessonPart, y: Double, height: Double)]

    init(lesson: Lesson, space: LessonSpace, english: Bool, spoken: [Double] = []) {
        self.lesson = lesson; self.space = space; self.english = english; self.spoken = spoken
        beats = lesson.beats(english, spoken: spoken); length = (beats.last?.end ?? 0) + 1.2
        var y = 0.0
        layout = lesson.parts.map { part in
            let h = LessonCards.height(part.card, width: space.drawer.width - 28, en: english)
            defer { y += h + 10 }
            return (part, y, h)
        }
    }

    // MARK: o tempo do final
    private func start(_ after: Int) -> Double { lesson.escape.map { beats[min(beats.count - 1, $0 + after)].start } ?? .infinity }
    var escapes: Double { start(0) }
    /// Antes daqui a mesa de verdade aparece por baixo; daqui em diante, os ladrilhos.
    var sucks: Double { start(2) - 1.2 }
    var returns: Double { start(4) }
    /// Quando o buraco sai do cartão.
    private var leavesCard: Double { escapes + 0.45 * (start(1) - escapes) }
    private func flight(_ who: LocalChatPersona) -> Double { who == .sig ? start(3) + 0.35 : start(2) + (Self.flights[who] ?? 1) }
    /// Quanto dura o voo até o buraco.
    static let pull = 1.35
    private static let falls = [0, 0.3, 0.5, 0.15, 0.85, 0.65]
    private func landingX(_ i: Int) -> Double { space.width * (0.1 + 0.115 * Double(i)) }

    /// Os mesmos tempos do desenho, para a trilha de som.
    var cues: LessonCues {
        func side(_ x: Double) -> Double { x / space.width * 2 - 1 }
        func place(_ who: LocalChatPersona) -> Double { Self.team.firstIndex(of: who).map { side(seat($0)) } ?? side(home.x) }
        var cues = LessonCues(length: length, lines: lesson.lines.enumerated().map { i, line in
            .init(at: beats[i].start + lesson.lead(i), who: line.speaker, side: line.speaker != lesson.owner ? place(line.speaker) : lesson.escape != nil && i == lesson.lines.count - 1 ? side(landingX(0)) : 0)
        })
        cues.bites = bites.map { .init(at: $0.at, who: .sig, side: side($0.point.x)) }
        guard lesson.escape != nil else { return cues }
        let everyone = [.sig] + Self.team
        cues.escapes = leavesCard; cues.sucks = start(2) - 0.7; cues.returns = returns
        cues.flights = everyone.map { .init(at: flight($0), who: $0, side: place($0)) }
        cues.landings = everyone.enumerated().map { i, who in .init(at: returns + 0.75 + Self.falls[i] + 0.55, who: who, side: side(landingX(i))) }
        cues.flip = cues.landings.last.map { $0.at + 1.3 }
        return cues
    }
    func line(at t: Double) -> Int { beats.lastIndex { t >= $0.start } ?? 0 }

    func setDesktop(_ image: CGImage?) {
        guard let image, let space2 = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        // A gaveta também é sugada, então entra na foto.
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space2, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let drawer = ImageRenderer(content: Canvas { [self] g, _ in
            var g = g; g.scaleBy(x: space.scale, y: space.scale); _ = drawerBox(g, start(2), now: 0)
        }.frame(width: space.screen.width, height: space.screen.height))
        drawer.scale = Double(w) / space.screen.width
        if let art = drawer.cgImage { context.draw(art, in: CGRect(x: 0, y: 0, width: w, height: h)) }
        guard let whole = context.makeImage() else { return }
        let tw = Double(w) / Double(Self.columns), th = Double(h) / Double(Self.rows)
        tiles = (0..<Self.columns * Self.rows).compactMap { i in
            whole.cropping(to: CGRect(x: Double(i % Self.columns) * tw, y: Double(i / Self.columns) * th, width: tw, height: th).integral).map { Image(decorative: $0, scale: 1) }
        }
        if tiles.count != Self.columns * Self.rows { tiles = [] }
    }

    // MARK: desenho

    func draw(_ context: GraphicsContext, time t: Double, now: Double) {
        var g = context
        g.scaleBy(x: space.scale, y: space.scale)
        if t >= escapes { finale(g, t, now: now); last = t; return }
        if let first = bites.first, t >= first.at - 0.5 { snack(g, t, now: now); last = t; return }
        let tip = drawerBox(g, t, now: now), open = LessonMath.ease(LessonMath.clamp(t / 0.45))
        island(g, t)
        let feet = home, spark = CGPoint(x: feet.x + 28 * 0.88, y: feet.y - 79 * 0.88), goal = tip ?? spark
        let dt = last < 0 || t < last ? 0 : t - last; last = t
        let k = dt == 0 ? 1 : 1 - exp(-dt * (tip == nil ? 6 : 16)), old = pen ?? spark
        let here = CGPoint(x: LessonMath.lerp(old.x, goal.x, k), y: LessonMath.lerp(old.y, goal.y, k))
        pen = here; trail.append(here); if trail.count > 12 { trail.removeFirst(trail.count - 12) }
        let away = LessonMath.clamp(hypot(here.x - spark.x, here.y - spark.y) / 80), d = CGPoint(x: here.x - feet.x, y: here.y - feet.y + 40), n = max(1, hypot(d.x, d.y))
        let shown = LessonBrush.fade(g, open)
        LessonBrush.companion(shown, lesson.owner, feet.x, feet.y, 0.88, look: away > 0.05 ? CGPoint(x: d.x / n, y: d.y / n) : CGPoint(x: 0.4, y: 0.1), now: now)
        for (i, dot) in trail.enumerated() { LessonBrush.dot(LessonBrush.fade(g, away * Double(i) / Double(trail.count) * 0.35), dot.x, dot.y, 5 * Double(i) / Double(trail.count), LessonInk.mint) }
        if lesson.owner == .sig || away > 0.05 { LessonBrush.spark(shown, here.x, here.y, 9, now: now) }
    }

    private var top: Double { space.notchHeight / space.scale }
    private var home: CGPoint { CGPoint(x: space.width / 2 - 212, y: top + 65) }

    /// Cresce do notch com quem explica e a frase de agora.
    private func island(_ g: GraphicsContext, _ t: Double) {
        let k = LessonMath.ease(LessonMath.clamp(t / 0.45)), w = LessonMath.lerp(max(120, space.notchWidth / space.scale), 524, k), h = LessonMath.lerp(max(4, top), top + 76, k)
        let x = space.width / 2 - w / 2, q = 14 * k, r = min(h / 2, LessonMath.lerp(12, 26, k))
        var shade = g; shade.addFilter(.shadow(color: .black.opacity(0.6 * k), radius: 13))
        shade.fill(Path { p in
            p.move(to: CGPoint(x: x - q, y: 0)); p.addQuadCurve(to: CGPoint(x: x, y: q), control: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h - r))
            p.addQuadCurve(to: CGPoint(x: x + r, y: h), control: CGPoint(x: x, y: h)); p.addLine(to: CGPoint(x: x + w - r, y: h))
            p.addQuadCurve(to: CGPoint(x: x + w, y: h - r), control: CGPoint(x: x + w, y: h)); p.addLine(to: CGPoint(x: x + w, y: q)); p.addQuadCurve(to: CGPoint(x: x + w + q, y: 0), control: CGPoint(x: x + w, y: 0))
        }, with: .color(.black))
        guard k > 0.98 else { return }
        let i = line(at: t), beat = beats[i], text = lesson.lines[i]
        LessonBrush.write(g, english ? "esc closes" : "esc fecha", x + w - 18, h - 20, 90, 10, color: LessonInk.muted.opacity(0.8), align: .trailing)
        // Quem não é o dono da aula fala por um balão, de onde está.
        guard text.speaker == lesson.owner else { return }
        let words = text.text(english).split(separator: " "), voice = spoken.indices.contains(i) && spoken[i] > 0 ? spoken[i] : nil
        let said = Int((t - beat.start - (voice == nil ? 0 : lesson.lead(i))) * (voice.map { Double(words.count) / $0 } ?? 2.6)) + 1
        let size = 17.0, left = x + 104, room = w - 104 - 22
        let lines = LessonBrush.lines(text.text(english), room, size, .medium)
        var index = 0, y = top + 10 + (lines.count == 1 ? 11 : 0)
        for row in lines {
            var pen = left
            for word in row.split(separator: " ") {
                LessonBrush.write(g, String(word), pen, y, room, size, weight: .medium, color: LessonInk.ink.opacity(index < said || index >= words.count ? 1 : 0.32))
                pen += LessonBrush.width(String(word) + " ", size, .medium); index += 1
            }
            y += size * 1.32
        }
    }

    @discardableResult private func drawerBox(_ g: GraphicsContext, _ t: Double, now: Double) -> CGPoint? {
        let box = space.drawer, head = 48.0, shown = layout.filter { t >= beats[$0.part.line].start }
        func end(_ i: Int) -> Double { i < 0 ? 0 : layout[i].y + layout[i].height + 10 }
        let i = shown.count - 1, grow = i < 0 ? 0 : LessonMath.ease(LessonMath.clamp((t - beats[layout[i].part.line].start) / 0.45))
        let total = head + 4 + LessonMath.lerp(end(i - 1), end(i), grow), h = min(total, box.height), scroll = max(0, total - box.height)
        var g = g; g.translateBy(x: (1 - LessonMath.ease(LessonMath.clamp(t / 0.45))) * (box.width + 40), y: 0)
        let rect = CGRect(x: box.minX, y: box.minY, width: box.width, height: h)
        var shade = g; shade.addFilter(.shadow(color: .black.opacity(0.75), radius: 17))
        LessonBrush.box(shade, rect, 22, .black)
        g.stroke(Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 22, style: .continuous), with: .color(.white.opacity(0.1)), lineWidth: 1)
        var tip: CGPoint?
        var inside = g; inside.clip(to: Path(CGRect(x: rect.minX, y: rect.minY + head, width: rect.width, height: max(0, h - head - 1))))
        let escaped = t >= leavesCard && t < returns
        for item in shown {
            let beat = beats[item.part.line], r = CGRect(x: box.minX + 14, y: box.minY + head + item.y - scroll, width: box.width - 28, height: item.height)
            guard r.maxY > box.minY else { continue }
            tip = LessonCards.draw(inside, item.part.card, r, progress: LessonMath.clamp((t - beat.start - 0.35) / (item.part.span * beat.duration)), now: now,
                                   entrance: LessonMath.ease(LessonMath.clamp((t - beat.start) / 0.35)), en: english, escaped: escaped) ?? tip
        }
        let y = box.minY + 25, gray = LessonInk.muted
        LessonBrush.dot(g, box.minX + 30, y, 12.5, Color(white: 0.15))
        g.stroke(Path(ellipseIn: CGRect(x: box.minX + 17.5, y: y - 12.5, width: 25, height: 25)), with: .color(LessonBrush.ring(lesson.owner)), lineWidth: 1.7)
        LessonBrush.companion(g, lesson.owner, box.minX + 30, y + 9, 0.2, now: 1)
        LessonBrush.write(g, lesson.title.text(english), box.minX + 52, y - 8, 260, 13.5, weight: .semibold)
        LessonBrush.line(g, [CGPoint(x: box.maxX - 28, y: y - 4.5), CGPoint(x: box.maxX - 19, y: y + 4.5)], gray, 1.7)
        LessonBrush.line(g, [CGPoint(x: box.maxX - 19, y: y - 4.5), CGPoint(x: box.maxX - 28, y: y + 4.5)], gray, 1.7)
        return tip
    }

    /// O centro do disco no cartão, com a gaveta já rolada.
    private var cage: CGPoint {
        guard let last = layout.last else { return CGPoint(x: space.width / 2, y: space.height / 2) }
        let box = space.drawer, scroll = max(0, 52 + last.y + last.height + 10 - box.height)
        return LessonCards.diskCenter(CGRect(x: box.minX + 14, y: box.minY + 48 + last.y - scroll, width: box.width - 28, height: last.height))
    }

    // MARK: a fome do Chomp

    private(set) lazy var bites: [(at: Double, point: CGPoint)] = {
        let box = space.drawer, high = min(box.height, 62 + (layout.last.map { $0.y + $0.height } ?? 0))
        return lesson.bites.map { (beats[$0.line].start + $0.at * beats[$0.line].duration, CGPoint(x: box.minX + $0.x * box.width, y: box.minY + $0.y * high)) }
    }()

    /// Ele pula de mordida em mordida, volta para a ilha satisfeito, e a equipe espia segurando a borda de baixo da tela.
    private func snack(_ g: GraphicsContext, _ t: Double, now: Double) {
        guard let first = bites.first, let final = bites.last else { return }
        let clamp = { (v: Double) in LessonMath.clamp(v) }, ease = LessonMath.ease, lerp = LessonMath.lerp
        if t < final.at + 0.25 {
            LessonBrush.fade(g, 1 - clamp((t - final.at) / 0.25)).drawLayer { layer in
                _ = drawerBox(layer, t, now: now)
                layer.blendMode = .destinationOut
                for (i, bite) in bites.enumerated() where t >= bite.at {
                    for j in 0..<9 { let a = Double(j) * 0.698 + Double(i); LessonBrush.dot(layer, bite.point.x + cos(a) * 46, bite.point.y + sin(a) * 46, 30, .black) }
                    LessonBrush.dot(layer, bite.point.x, bite.point.y, 56, .black)
                }
            }
        }
        // Migalhas.
        for (i, bite) in bites.enumerated() {
            let u = t - bite.at
            guard u > 0, u < 0.9 else { continue }
            for j in 0..<9 {
                let a = LessonMath.noise(Double(i * 9 + j)) * 6.28, v = 60 + 90 * LessonMath.noise(Double(i + j))
                LessonBrush.box(LessonBrush.fade(g, 1 - u / 0.9), CGRect(x: bite.point.x + cos(a) * v * u * 1.6, y: bite.point.y + sin(a) * v * u + 260 * u * u, width: 5, height: 5), 1.5, j % 4 == 0 ? LessonInk.mint : Color(white: 0.24))
            }
        }
        island(g, t)
        var at = home, size = 0.88, sx = 1.0, sy = 1.0, from = (at: first.at - 0.5, point: home), landed = true
        for bite in bites {
            let goal = CGPoint(x: bite.point.x, y: bite.point.y + 30)
            if t < bite.at {
                let quick = min(0.34, bite.at - from.at), k = ease(clamp((t - bite.at + quick) / quick)), jumps = k > 0 && k < 1
                at = CGPoint(x: lerp(from.point.x, goal.x, k), y: lerp(from.point.y, goal.y, k) - sin(k * .pi) * 46)
                size = 1.05; sx = jumps ? 0.92 : 1.08; sy = jumps ? 1.1 : 0.9; landed = false
                break
            }
            from = (bite.at, goal)
        }
        if landed {
            let k = ease(clamp((t - from.at - 0.35) / 0.6))
            at = CGPoint(x: lerp(from.point.x, home.x, k), y: lerp(from.point.y, home.y, k) - sin(k * .pi) * 60); size = lerp(1.05, 0.88, k)
        }
        let watching = beats[min(beats.count - 1, 2)].start + 0.5
        for (i, who) in Self.team.enumerated() {
            let up = ease(clamp((t - watching - Double(i) * 0.38) / 0.35)) * (1 - ease(clamp((t - length + 0.5) / 0.4)))
            guard up > 0 else { continue }
            // Quem fala balança para baixo: para cima abriria um vão na borda.
            let talks = lesson.lines[line(at: t)].speaker == who
            LessonBrush.peek(g, who, seat(i), space.height + (1 - up) * 150 + (talks ? 5 * abs(sin(t * 7)) : 0), 210)
        }
        // Cada um fala por um balão em cima dele, como na aula do buraco negro.
        for (i, line) in lesson.lines.enumerated() where line.speaker != lesson.owner {
            guard let place = Self.team.firstIndex(of: line.speaker) else { continue }
            let u = t - beats[i].start - lesson.lead(i) + 0.1, stays = beats[i].duration
            if u > 0, u < stays { balloon(g, line.text(english), CGPoint(x: seat(place), y: space.height - 112), u, stays) }
        }
        // Quando alguém reclama, ele abre os olhos e encara.
        let speaker = lesson.lines[line(at: t)].speaker, accuser = landed ? Self.team.firstIndex(of: speaker) : nil
        let d = accuser.map { CGPoint(x: seat($0) - at.x, y: space.height - at.y) } ?? .zero, n = max(1, hypot(d.x, d.y))
        LessonBrush.companion(g, .sig, at.x, at.y, size, look: CGPoint(x: d.x / n, y: d.y / n), now: now, sx: sx, sy: sy, happy: accuser == nil && t > final.at + 0.35)
        LessonBrush.spark(g, at.x + 28 * size, at.y - 79 * size, 9, now: now)
    }

    // MARK: o final

    static let team: [LocalChatPersona] = [.rita, .ada, .gantt, .elinor, .toni]
    /// Quando cada um voa. O Gantt espera terminar de reclamar.
    private static let flights: [LocalChatPersona: Double] = [.rita: 0.75, .ada: 1.3, .gantt: 2.95, .elinor: 1.85, .toni: 2.4]
    private func seat(_ i: Int) -> Double { space.width * (0.15 + 0.14 * Double(i)) }

    /// O caminho em espiral até o buraco. `u` de 0 a 1.
    static func spiral(from p: CGPoint, to hole: CGPoint, _ u: Double, turns: Double = 2.6) -> (point: CGPoint, pull: Double) {
        let e = u * u * (3 - 2 * u) * 0.35 + u * u * 0.65, a = atan2(p.y - hole.y, p.x - hole.x) + turns * e, r = hypot(p.x - hole.x, p.y - hole.y) * (1 - e)
        return (CGPoint(x: hole.x + cos(a) * r, y: hole.y + sin(a) * r), e)
    }

    private func finale(_ context: GraphicsContext, _ t: Double, now: Double) {
        guard let escape = lesson.escape else { return }
        let clamp = { (v: Double) in LessonMath.clamp(v) }, ease = LessonMath.ease, lerp = LessonMath.lerp
        let W = space.width, H = space.height, center = CGPoint(x: W / 2, y: H * 0.53), floor = H - 12, size = 0.95
        let all = CGRect(x: -20, y: -20, width: W + 40, height: H + 40)
        guard t < returns else { comeback(context, t - returns, t, now: now, center: center, floor: floor, size: size, all: all); return }
        let out = leavesCard, m = ease(clamp((t - out) / 1.8)), from = cage
        let hole = CGPoint(x: lerp(from.x, center.x, m), y: lerp(from.y, center.y, m) - sin(m * .pi) * 40)
        let grow = clamp((t - start(1)) / (returns - 1 - start(1))), swell = clamp((t - returns + 0.75) / 0.75)
        let radius = lerp(33, lerp(58, 150, grow), m) * (1 + 0.03 * sin(t * 9) * m) + pow(swell, 3) * W
        var g = context
        g.translateBy(x: sin(t * 47) * 4 * grow, y: cos(t * 39) * 4 * grow)
        var flying: [(Int, CGPoint, Double)] = []
        if t >= sucks {
            g.fill(Path(all), with: .radialGradient(Gradient(colors: [Color(.sRGB, red: 0.227, green: 0.133, blue: 0.031), Color(.sRGB, red: 0.07, green: 0.04, blue: 0.016), Color(.sRGB, red: 0.016, green: 0.012, blue: 0.012)]), center: hole, startRadius: radius, endRadius: W * 0.75))
            let tw = W / Double(Self.columns), th = H / Double(Self.rows), first = start(2) - 0.7, span = start(3) + 0.7 - first - 1.1, reach = hypot(W, H) / 2, shiver = Double(Int(t * 20))
            for i in tiles.indices {
                let p = CGPoint(x: (Double(i % Self.columns) + 0.5) * tw, y: (Double(i / Self.columns) + 0.5) * th)
                let leaves = first + span * (0.72 * min(1, hypot(p.x - center.x, p.y - center.y) / reach) + 0.28 * LessonMath.noise(Double(i))), u = clamp((t - leaves) / 1.1)
                if u >= 1 { continue }
                if u > 0 { flying.append((i, p, u)); continue }
                let tug = clamp((t - leaves + 0.5) / 0.5) * 3
                g.draw(tiles[i], in: CGRect(x: p.x - tw / 2 + (LessonMath.noise(Double(i) + shiver) - 0.5) * tug, y: p.y - th / 2 + (LessonMath.noise(Double(i) + 7 + shiver) - 0.5) * tug, width: tw + 1.2, height: th + 1.2))
            }
        } else { drawerBox(g, t, now: now) }
        g.fill(Path(all), with: .color(.black.opacity(0.42 * ease(clamp((t - start(1)) / 1.5)))))
        if t < sucks { LessonBrush.glow(g, hole.x, hole.y, radius, W * 0.42, LessonInk.amber, 0.22 * m) }
        for (i, p, u) in flying {
            let way = Self.spiral(from: p, to: hole, u), z = 1 - 0.86 * way.pull, tw = W / Double(Self.columns), th = H / Double(Self.rows)
            var piece = g; piece.translateBy(x: way.point.x, y: way.point.y); piece.rotate(by: .radians((LessonMath.noise(Double(i)) - 0.5) * 7 * way.pull)); piece.scaleBy(x: z, y: z)
            piece.draw(tiles[i], in: CGRect(x: -tw / 2, y: -th / 2, width: tw, height: th))
        }
        for i in 0..<Int(46 * m) {
            let n = Double(i), u = (t * 0.5 + LessonMath.noise(n)).truncatingRemainder(dividingBy: 1), a = LessonMath.noise(n + 50) * 2 * .pi + u * 3, r = radius + W * 0.5 * (1 - u) * (0.4 + LessonMath.noise(n + 9))
            g.stroke(Path { $0.addArc(center: hole, radius: r, startAngle: .radians(a), endAngle: .radians(a + 0.16), clockwise: false) }, with: .color((i % 4 == 0 ? LessonInk.mint : LessonInk.cream).opacity(0.5 * u * grow)), lineWidth: 1.6)
        }
        for (i, who) in Self.team.enumerated() {
            let rise = ease(clamp((t - start(1) + 0.25 - Double(i) * 0.14) / 0.4))
            if rise > 0 { person(g, who, CGPoint(x: seat(i), y: floor + (1 - rise) * 110 * size), size, leaves: flight(who), t, now, hole, grow) }
        }
        for (i, line) in lesson.lines.enumerated() where line.speaker != lesson.owner {
            guard let place = Self.team.firstIndex(of: line.speaker) else { continue }
            let late = lesson.lead(i) - 0.1, stays = min(beats[i].duration + 0.4, line.speaker == .gantt ? 2.9 : .infinity), u = t - beats[i].start - late
            if u > 0, u < stays { balloon(g, line.text(english), CGPoint(x: seat(place), y: floor - 86 * size), u, stays) }
        }
        // Antes de escapar, quem desenha o buraco é o cartão.
        if t >= out { LessonBrush.blackHole(g, hole.x, hole.y, radius, now: now, grains: Int(460 * min(1, pow(150 / radius, 1.5)))) }
        let leaves = flight(.sig)
        // A ilha vai junto com ele, com a fala dentro: gira, encolhe e some no buraco.
        let u = clamp((t - leaves) / Self.pull)
        if u < 1 {
            let from = CGPoint(x: W / 2, y: top + 38), way = Self.spiral(from: from, to: hole, u, turns: 2.2), z = 1 - 0.94 * way.pull
            var torn = g
            torn.translateBy(x: way.point.x, y: way.point.y); torn.rotate(by: .radians(way.pull * 4)); torn.scaleBy(x: z, y: z); torn.translateBy(x: -from.x, y: -from.y)
            island(torn, t)
        }
        person(g, .sig, home, 0.88, leaves: leaves, t, now, hole, grow)
        if t < leaves { LessonBrush.spark(g, home.x + 28 * 0.88, home.y - 79 * 0.88, 9, now: now) }
        if swell > 0.72 { g.fill(Path(all), with: .color(.black.opacity((swell - 0.72) / 0.28))) }
    }

    private func person(_ g: GraphicsContext, _ who: LocalChatPersona, _ at: CGPoint, _ size: Double, leaves: Double, _ t: Double, _ now: Double, _ hole: CGPoint, _ grow: Double) {
        let u = LessonMath.clamp((t - leaves) / Self.pull)
        guard u < 1 else { return }
        guard u > 0 else {
            let d = CGPoint(x: hole.x - at.x, y: hole.y - at.y), n = max(1, hypot(d.x, d.y))
            LessonBrush.companion(g, who, at.x, at.y, size, look: CGPoint(x: d.x / n, y: d.y / n), now: now, turn: sin(t * 22) * 0.05 * grow)
            return
        }
        let way = Self.spiral(from: CGPoint(x: at.x, y: at.y - 40 * size), to: hole, u, turns: 3.4), z = size * (1 - 0.8 * way.pull)
        LessonBrush.companion(g, who, way.point.x, way.point.y + 40 * z, z, now: now, turn: way.pull * 9, sx: 1 - 0.25 * sin(u * .pi), sy: 1 + 0.5 * sin(u * .pi))
    }

    /// Balão de fala, com a ponta em quem está falando.
    private func balloon(_ g: GraphicsContext, _ text: String, _ tip: CGPoint, _ u: Double, _ stays: Double) {
        let k = LessonMath.ease(LessonMath.clamp(u / 0.25)), w = LessonBrush.width(text, 15, .medium) + 32, h = 40.0
        let x = LessonMath.clamp(tip.x - w * 0.35, 10, space.width - w - 10)
        var g = LessonBrush.fade(g, k * LessonMath.clamp((stays - u) / 0.2))
        g.translateBy(x: tip.x, y: tip.y); g.scaleBy(x: 0.8 + 0.2 * k, y: 0.8 + 0.2 * k); g.translateBy(x: -tip.x, y: -tip.y)
        var shape = Path(roundedRect: CGRect(x: x, y: tip.y - h - 10, width: w, height: h), cornerRadius: 14, style: .continuous)
        shape.move(to: CGPoint(x: tip.x - 8, y: tip.y - 10.5)); shape.addLine(to: tip); shape.addLine(to: CGPoint(x: tip.x + 8, y: tip.y - 10.5)); shape.closeSubpath()
        var shade = g; shade.addFilter(.shadow(color: .black.opacity(0.6), radius: 9))
        shade.fill(shape, with: .color(Color(.sRGB, red: 41 / 255, green: 41 / 255, blue: 45 / 255)))
        LessonBrush.write(g, text, x + 16, tip.y - h, w, 15, LessonMath.clamp(u / 0.9), weight: .medium)
    }

    /// O portal abre sobre a mesa de verdade, que nunca saiu do lugar, e a equipe cai do céu.
    private func comeback(_ g: GraphicsContext, _ u: Double, _ t: Double, now: Double, center: CGPoint, floor: Double, size: Double, all: CGRect) {
        let clamp = { (v: Double) in LessonMath.clamp(v) }, r = LessonMath.ease(clamp((u - 0.25) / 1.3)) * hypot(space.width, space.height) * 0.56
        func circle(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)) }
        if r > 0 { var inside = g; inside.clip(to: circle(r)); drawerBox(inside, t, now: now) }
        if u < 1.6 {
            var dark = Path(all); dark.addPath(circle(r))
            g.fill(dark, with: .color(.black), style: FillStyle(eoFill: true))
            if r > 0 { g.stroke(circle(r), with: .color(LessonInk.amber), lineWidth: 16); g.stroke(circle(max(0, r - 8)), with: .color(Color(.sRGB, red: 1, green: 0.953, blue: 0.855)), lineWidth: 6) }
        }
        // A ilha foi sugada e não volta: a última fala sai do balão, em cima dele.
        for (i, who) in ([.sig] + Self.team).enumerated() {
            let falls = 0.75 + Self.falls[i], a = clamp((u - falls) / 0.55), d = u - falls - 0.55, wobble = d > 0 ? exp(-d * 6) * sin(d * 20) : 0
            guard u >= falls else { continue }
            let y = LessonMath.lerp(-60, floor, a * a), flipped = who == .toni ? 1 - LessonMath.ease(clamp((d - 1.3) / 0.4)) : 0, x = landingX(i)
            LessonBrush.companion(g, who, x, y - 88 * size * flipped, size, look: CGPoint(x: 0, y: a < 1 ? -1 : 0), now: now,
                                  turn: (a < 1 ? (1 - a) * (i % 2 == 1 ? 5 : -5) : 0) + .pi * flipped, sx: 1 + 0.28 * wobble, sy: 1 - 0.28 * wobble, happy: d > 0.4)
            if who == .sig, a >= 1 { LessonBrush.spark(g, x + 28 * size, y - 84 * size, 9, now: now) }
        }
        if let i = lesson.lines.indices.last, u > lesson.lead(i) - 0.1 {
            balloon(g, lesson.lines[i].text(english), CGPoint(x: landingX(0), y: floor - 100 * size), u - lesson.lead(i) + 0.1, .infinity)
        }
    }
}

struct LessonStageView: View {
    let stage: LessonStage
    let began: Date
    let calm: Bool
    @State private var line = 0

    var body: some View {
        TimelineView(.animation) { frame in
            let t = min(stage.length, max(0, frame.date.timeIntervalSince(began)))
            Canvas { g, _ in stage.draw(g, time: t, now: calm ? 0 : t) }
                .onChange(of: stage.line(at: t)) { _, now in line = now }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.lesson.lines[line].text(stage.english))
        .onChange(of: line, initial: true) { _, now in AccessibilityNotification.Announcement(stage.lesson.lines[now].text(stage.english)).post() }
    }
}
