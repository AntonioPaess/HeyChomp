import SwiftUI

/// Os cartões da gaveta. Cada um devolve onde a faísca está desenhando.
@MainActor enum LessonCards {
    static let margin = 16.0, top = 44.0
    static func title(_ card: LessonCard, _ en: Bool) -> String {
        switch card {
        case .curvedSpace: en ? "Curved space" : "Espaço curvo"
        case .analogy: en ? "It's like this" : "É como se fosse"
        case .lightDisk: en ? "Disk of light" : "Disco de luz"
        case .board(let board): board.title(en)
        }
    }
    private static func rowHeight(_ row: [LessonPair], _ width: Double, _ en: Bool) -> Double {
        max(LessonBrush.height(row[0].text(en), 104, 14, .semibold), LessonBrush.height(row[1].text(en), width - margin * 2 - 146, 14)) + 18
    }
    static func height(_ card: LessonCard, width: Double, en: Bool) -> Double {
        switch card {
        case .curvedSpace: top + 196
        case .analogy(let rows): top + rows.reduce(0) { $0 + rowHeight($1, width, en) } + 4
        case .lightDisk: top + 152
        case .board(let board): LessonBoards.height(board, width: width)
        }
    }
    /// O centro do disco dentro do cartão, de onde o buraco escapa.
    static func diskCenter(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.minY + top + 62) }

    static func draw(_ g: GraphicsContext, _ card: LessonCard, _ r: CGRect, progress p: Double, now: Double, entrance: Double, en: Bool, escaped: Bool) -> CGPoint? {
        var g = LessonBrush.fade(g, entrance)
        g.translateBy(x: 0, y: (1 - entrance) * 10)
        LessonBrush.box(g, r, 14, LessonInk.card)
        var tip: CGPoint?
        if p > 0 {
            switch card {
            case .curvedSpace: tip = space(g, r, p, now, en)
            case .analogy(let rows): tip = analogy(g, rows, r, p, en)
            case .lightDisk: tip = disk(g, r, p, now, en, escaped)
            case .board(let board): tip = LessonBoards.draw(g, board, r, p, now, en)
            }
        }
        // Por último: no globo, o desenho ocupa o cartão inteiro.
        LessonBrush.write(g, title(card, en), r.minX + margin, r.minY + 13, r.width - margin * 2, 14)
        if case .board(let board) = card, let caution = board.caution(en) { LessonBrush.write(g, caution, r.maxX - margin, r.minY + 15, 120, 11, color: LessonInk.muted, align: .trailing) }
        g.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 14, style: .continuous), with: .color(.white.opacity(0.075)), lineWidth: 1)
        return tip
    }

    static func analogy(_ g: GraphicsContext, _ rows: [[LessonPair]], _ r: CGRect, _ p: Double, _ en: Bool) -> CGPoint? {
        let x = r.minX + margin, w = r.width - margin * 2
        var y = r.minY + top, tip: CGPoint?
        for (i, row) in rows.enumerated() {
            let k = LessonMath.part(p, i, rows.count, 0.1)
            if k > 0 {
                if i > 0 { LessonBrush.line(g, [CGPoint(x: x, y: y - 7), CGPoint(x: x + w, y: y - 7)], .white.opacity(0.075), 1) }
                tip = LessonBrush.write(g, row[0].text(en), x, y + 2, 104, 14, LessonMath.clamp(k * 3), weight: .semibold) ?? tip
                let a = LessonMath.clamp(k * 3 - 0.8)
                if a > 0 {
                    LessonBrush.line(g, [CGPoint(x: x + 110, y: y + 11), CGPoint(x: x + 110 + 18 * a, y: y + 11)], LessonInk.mint, 1.6)
                    if a >= 1 { LessonBrush.line(g, [CGPoint(x: x + 123, y: y + 7), CGPoint(x: x + 128, y: y + 11), CGPoint(x: x + 123, y: y + 15)], LessonInk.mint, 1.6) }
                }
                tip = LessonBrush.write(g, row[1].text(en), x + 146, y + 2, w - 146, 14, LessonMath.clamp(k * 2 - 0.9), color: LessonInk.body) ?? tip
            }
            y += rowHeight(row, r.width, en)
        }
        return tip
    }

    static func disk(_ g: GraphicsContext, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool, _ escaped: Bool) -> CGPoint? {
        let c = diskCenter(r)
        if !escaped { LessonBrush.blackHole(g, c.x, c.y, 33, now: now, progress: LessonMath.ease(LessonMath.clamp(p * 1.6))) }
        let note = escaped ? (en ? "Huh. Where did it go?" : "Ué. Cadê?") : (en ? "The gas spins so fast that it heats up and glows." : "O gás gira tão rápido que esquenta e brilha.")
        LessonBrush.write(g, note, r.minX + margin, r.maxY - 25, r.width - margin * 2, 12, LessonMath.clamp(p * 3 - 2), color: LessonInk.muted)
        return p < 0.6 ? CGPoint(x: c.x + cos(p * 21) * 62, y: c.y + sin(p * 21) * 17) : nil
    }

    /// A malha afunda, a luz cai, e o anel marca de onde ela não volta.
    static func space(_ g: GraphicsContext, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool) -> CGPoint? {
        let clamp = { (v: Double) in LessonMath.clamp(v) }, lerp = LessonMath.lerp
        let cx = r.midX, cy = r.minY + top + 50, half = 110.0
        let mesh = clamp(p / 0.5), light = clamp((p - 0.52) / 0.24), ring = clamp((p - 0.74) / 0.24), sink = LessonMath.ease(clamp(mesh * 2 - 0.7))
        func at(_ x: Double, _ z: Double) -> CGPoint { CGPoint(x: cx + x * half * (1 + 0.34 * z), y: cy + z * 40 + 98 * sink / (1 + (x * x + z * z * 1.1) / 0.085)) }
        var tip: CGPoint?
        // Quatro faixas de brilho: a malha clareia perto do poço.
        var bands = [Path](repeating: Path(), count: 4)
        func thread(_ k: Double, _ f: (Double) -> (Double, Double)) {
            guard k > 0 else { return }
            var last: CGPoint?
            for i in 0...Int(60 * k) {
                let (x, z) = f(Double(i) / 30 - 1), point = at(x, z)
                if let last { let band = min(3, Int(clamp(1 - hypot(x, z) * 0.75) * 4)); bands[band].move(to: last); bands[band].addLine(to: point) }
                last = point
            }
            if k < 1 { tip = last }
        }
        for j in 0..<11 { let z = Double(j) / 5 - 1; thread(LessonMath.part(clamp(mesh * 2.6), j, 11, 0.6)) { ($0, z) } }
        for j in 0..<15 { let x = Double(j) / 7 - 1; thread(LessonMath.part(clamp(mesh * 2.6), j, 15, 0.6)) { (x, $0) } }
        for (i, path) in bands.enumerated() {
            let v = (Double(i) + 0.5) / 4
            g.stroke(path, with: .color(LessonInk.ink.opacity((0.16 + 0.5 * v) * (1 - 0.35 * light))), style: StrokeStyle(lineWidth: 0.8 + 0.7 * v, lineCap: .round))
        }
        let bottom = at(0, 0), bx = cx - half * 0.27, by = at(-0.27, 0).y, ax = cx - half * 0.98, ay = cy - 14
        if light > 0 {
            func wave(_ u: Double) -> CGPoint {
                let m = sin(u * 44 - (p >= 1 ? now * 7 : 0)) * 5.4 * min(1, u * 8, (1 - u) * 8)
                return CGPoint(x: lerp(ax, bx, u) + m * 0.55, y: lerp(ay, by - 3, u) - m * 0.8)
            }
            let seen = Int(90 * clamp(light * 1.5)), points = (0...seen).map { wave(Double($0) / 90) }
            LessonBrush.line(g, points, LessonInk.amber, 2.4)
            if light < 0.66 { tip = points.last }
            let d = clamp(light * 3 - 2)
            if d > 0 {
                func fall(_ u: Double) -> CGPoint { CGPoint(x: lerp(lerp(bx, bottom.x - 3, u), bottom.x - 3, u), y: lerp(by, bottom.y - 10, u)) }
                let way = (0...Int(20 * d)).map { fall(Double($0) / 20) }
                LessonBrush.line(g, way, LessonInk.amber, 2.4)
                if light < 1 { tip = way.last }
                if d >= 1 {
                    let e = fall(1), z = fall((now * 0.7).truncatingRemainder(dividingBy: 1))
                    LessonBrush.line(g, [CGPoint(x: e.x - 5, y: e.y - 6), e, CGPoint(x: e.x + 5, y: e.y - 6)], LessonInk.amber, 2.4)
                    LessonBrush.dot(g, z.x, z.y, 3, .white)
                }
            }
        }
        if ring > 0 {
            let points = (0...Int(48 * clamp(ring * 2))).map { i in let a = Double.pi + Double(i) / 48 * 2 * .pi; return at(cos(a) * 0.27, sin(a) * 0.24) }
            LessonBrush.line(g, points, LessonInk.mint, 3.2)
            if ring < 0.5 { tip = points.last }
            let c = clamp(ring * 3 - 1.4)
            if c > 0 {
                let a = at(0.27, 0), b = CGPoint(x: r.maxX - margin - 46, y: r.minY + top + 12)
                LessonBrush.dot(g, a.x, a.y, 3.6, LessonInk.mint)
                g.stroke(Path { $0.move(to: a); $0.addQuadCurve(to: CGPoint(x: lerp(a.x, b.x, c), y: lerp(a.y, b.y, c)), control: CGPoint(x: a.x + 14, y: b.y + 34)) }, with: .color(LessonInk.mint), lineWidth: 1.5)
            }
            tip = LessonBrush.write(g, en ? "event horizon" : "horizonte de eventos", r.maxX - margin, r.minY + top - 7, 200, 13, clamp(ring * 3 - 2), weight: .medium, color: LessonInk.mint, align: .trailing) ?? tip
        }
        LessonBrush.write(g, en ? "Past the ring, not even light gets out." : "Depois do anel, nem a luz consegue sair.", r.minX + margin, r.maxY - 25, r.width - margin * 2, 12, clamp(ring * 3 - 2), color: LessonInk.muted)
        return tip
    }
}
