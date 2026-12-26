import SwiftUI

/// O desenho dos cartões que a IA preenche. Cada um devolve onde a faísca está.
@MainActor enum LessonBoards {
    private static let margin = LessonCards.margin, top = LessonCards.top
    private static let hair = Color.white.opacity(0.09)
    private static func inner(_ width: Double) -> Double { width - margin * 2 }
    private static func clamp(_ v: Double) -> Double { LessonMath.clamp(v) }
    private static func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { LessonMath.lerp(a, b, k) }
    private static func ease(_ k: Double) -> Double { LessonMath.ease(clamp(k)) }
    private static func part(_ p: Double, _ i: Int, _ n: Int, _ over: Double) -> Double { LessonMath.part(p, i, n, over) }

    // MARK: medidas

    private static func pointHeight(_ s: String, _ w: Double) -> Double { LessonBrush.height(s, inner(w) - 24, 14) + 11 }
    private static func stepHeight(_ s: String, _ w: Double) -> Double { max(30, LessonBrush.height(s, inner(w) - 34, 14) + 12) }
    private static func markHeight(_ m: LessonBoard.Mark, _ w: Double) -> Double { max(22, LessonBrush.height(m.fact, inner(w) - 72, 14, .medium)) + 10 }
    private static func rowHeight(_ row: [String], _ w: Double) -> Double {
        let cell = (inner(w) - 84) / 2 - 6
        return max(38, max(LessonBrush.height(row[0], 72, 13), row.dropFirst().map { LessonBrush.height($0, cell, 13) }.max() ?? 0) + 14)
    }
    private static func sumHeight(_ s: LessonBoard.Step, _ w: Double) -> Double { (tall(s) ? 46 : 28) + (s.note.isEmpty ? 0 : LessonBrush.height(s.note, inner(w), 12) + 3) + 10 }
    private static func tall(_ s: LessonBoard.Step) -> Bool { s.terms.contains { if case .fraction = $0 { true } else { false } } }
    private static func likeHeight(_ q: [String], _ w: Double) -> Double { max(LessonBrush.height(q[0], 104, 14, .semibold), LessonBrush.height(q[1], inner(w) - 146, 14)) + 18 }

    static func height(_ board: LessonBoard, width w: Double) -> Double {
        switch board {
        case .person(_, _, let what): top + max(110, 54 + LessonBrush.height(what, inner(w) - 94, 14) + 14)
        case .timeline(let marks): top + 66 + marks.reduce(0) { $0 + markHeight($1, w) }
        case .points(let title, let items): top + (title.isEmpty ? 0 : LessonBrush.height(title, inner(w), 19, .light) + 12) + items.reduce(0) { $0 + pointHeight($1, w) } + 5
        case .steps(let items): top + items.reduce(0) { $0 + stepHeight($1, w) } + 4
        case .compare(_, let rows): top + 40 + rows.reduce(0) { $0 + rowHeight($1, w) }
        case .figures(let items): top + 34 + (items.map { LessonBrush.height($0.label, inner(w) / Double(items.count) - 18, 12) }.max() ?? 0) + 14
        case .bars(let items): top + Double(items.count) * 48 + 4
        case .curve, .layers: top + 158
        case .place: 236
        case .sum(let steps): top + steps.reduce(0) { $0 + sumHeight($1, w) } + 4
        case .code(let lines, _, let output): top + Double(lines.count) * 18 + 24 + (output.isEmpty ? 0 : 24)
        case .ideas: top + 190
        case .likeness(let rows): top + rows.reduce(0) { $0 + likeHeight($1, w) } + 4
        case .drawing(let kind):
            switch kind {
            case .engine: top + 190
            case .solar: top + 176
            case .dna: top + 150
            case .gradient: top + 160
            case .curved: top + 196
            case .disk: top + 152
            }
        }
    }

    static func draw(_ g: GraphicsContext, _ board: LessonBoard, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool) -> CGPoint? {
        switch board {
        case .person(let name, let dates, let what): person(g, name, dates, what, r, p)
        case .timeline(let marks): timeline(g, marks, r, p, en)
        case .points(let title, let items): points(g, title, items, r, p)
        case .steps(let items): steps(g, items, r, p)
        case .compare(let sides, let rows): compare(g, sides, rows, r, p)
        case .figures(let items): figures(g, items, r, p, en)
        case .bars(let items): bars(g, items, r, p)
        case .curve(let from, let to, let value, let note, let points): curve(g, from, to, value, note, points, r, p)
        case .layers(let names): layers(g, names, r, p)
        case .place(let name, let what, let latitude, let longitude): place(g, name, what, latitude, longitude, r, p, now, en)
        case .sum(let steps): sum(g, steps, r, p)
        case .code(let lines, let focus, let output): code(g, lines, focus, output, r, p, en)
        case .ideas(let center, let branches): ideas(g, center, branches, r, p, now)
        case .likeness(let rows): likeness(g, rows, r, p)
        case .drawing(let kind):
            switch kind {
            case .engine: engine(g, r, p, now, en)
            case .solar: solar(g, r, p, now, en)
            case .dna: dna(g, r, p, now, en)
            case .gradient: gradient(g, r, p, en)
            case .curved: LessonCards.space(g, r, p, now, en)
            case .disk: LessonCards.disk(g, r, p, now, en, false)
            }
        }
    }

    // MARK: peças comuns

    private static func rule(_ g: GraphicsContext, _ x: Double, _ y: Double, _ x2: Double, _ y2: Double, _ color: Color = hair, _ width: Double = 1) {
        LessonBrush.line(g, [CGPoint(x: x, y: y), CGPoint(x: x2, y: y2)], color, width)
    }
    /// A régua de tracinhos do Timer e da Memória.
    private static func ruler(_ g: GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ n: Int, _ mark: (Double, Int) -> (Color, Double)) {
        let thick = min(2.2, w / Double(n) * 0.5)
        for i in 0..<n {
            let (color, k) = mark(Double(i) / Double(n - 1), i), at = x + 1 + Double(i) * (w - 2) / Double(n - 1)
            rule(g, at, y + h * (1 - k) / 2, at, y + h * (1 + k) / 2, color, thick)
        }
    }
    /// O maior tamanho em que o texto cabe numa linha.
    static func fit(_ text: String, _ width: Double, _ size: Double, _ weight: Font.Weight = .regular, least: Double = 11) -> Double {
        // As letras pequenas são mais espaçadas que as grandes: a conta direta cortaria o fim.
        var size = size
        while size > least, LessonBrush.width(text, size, weight) > width { size -= 0.5 }
        return max(least, size)
    }
    private static func short(_ text: String, _ width: Double, _ size: Double, _ weight: Font.Weight = .regular) -> String {
        guard LessonBrush.width(text, size, weight) > width else { return text }
        var cut = text
        while cut.count > 1, LessonBrush.width(cut + "…", size, weight) > width { cut.removeLast() }
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }
    /// Uma linha só, no meio de `x`.
    @discardableResult private static func middle(_ g: GraphicsContext, _ text: String, _ x: Double, _ y: Double, _ size: Double, _ reveal: Double, weight: Font.Weight = .regular, color: Color = LessonInk.ink) -> CGPoint? {
        LessonBrush.write(g, text, x - LessonBrush.width(text, size, weight) / 2, y, 999, size, reveal, weight: weight, color: color)
    }
    private static func number(_ v: Double, final: Double, _ en: Bool) -> String {
        let locale = Locale(identifier: en ? "en_US" : "pt_BR")
        if abs(final) >= 1_000_000 { return v.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(locale)) }
        let digits = final == final.rounded() ? 0 : min(3, max(1, "\(final)".split(separator: ".").last?.count ?? 1))
        return v.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    // MARK: texto

    private static func person(_ g: GraphicsContext, _ name: String, _ dates: String, _ what: String, _ r: CGRect, _ p: Double) -> CGPoint? {
        let x = r.minX + margin, y = r.minY + top, w = inner(r.width) - 94
        var frame = LessonBrush.fade(g, clamp(p * 3))
        frame.clip(to: Path(roundedRect: CGRect(x: x, y: y, width: 78, height: 94), cornerRadius: 10, style: .continuous))
        LessonBrush.box(frame, CGRect(x: x, y: y, width: 78, height: 94), 0, Color(white: 0.165))
        LessonBrush.dot(frame, x + 39, y + 38, 17, Color(white: 0.3))
        frame.fill(Path(ellipseIn: CGRect(x: x + 7, y: y + 62, width: 64, height: 66)), with: .color(Color(white: 0.3)))
        let size = fit(name, w, 30, .light, least: 15), at = x + 94
        var tip = LessonBrush.write(g, short(name, w, size, .light), at, y + (30 - size) / 2 - 4, 999, size, part(p, 0, 3, 0.2), weight: .light)
        tip = LessonBrush.write(g, dates, at, y + 36, w, 12, part(p, 1, 3, 0.2), color: LessonInk.muted) ?? tip
        return LessonBrush.write(g, what, at, y + 54, w, 14, part(p, 2, 3, 0.2), color: LessonInk.body) ?? tip
    }

    private static func timeline(_ g: GraphicsContext, _ marks: [LessonBoard.Mark], _ r: CGRect, _ p: Double, _ en: Bool) -> CGPoint? {
        let x = r.minX + margin, w = inner(r.width), n = marks.count, a = Double(marks[0].year), span = max(1, Double(marks[n - 1].year) - a), ticks = 62
        func pos(_ i: Int) -> Double { (Double(marks[i].year) - a) / span }
        let f = clamp(p * 1.06) * Double(n), current = min(n - 1, Int(f)), at = lerp(current > 0 ? pos(current - 1) : 0, pos(current), ease((f - Double(current)) * 3))
        let events = Set(marks.indices.map { Int((pos($0) * Double(ticks - 1)).rounded()) })
        ruler(g, x, r.minY + top + 2, w, 28, ticks) { q, i in (q <= at + 0.004 ? LessonInk.mint : Color(.sRGB, red: 0.12, green: 0.35, blue: 0.26), events.contains(i) ? 1 : 0.62) }
        let hx = x + 1 + at * (w - 2), hy = r.minY + top + 35
        g.fill(Path { $0.addLines([CGPoint(x: hx, y: hy), CGPoint(x: hx + 5, y: hy + 8), CGPoint(x: hx - 5, y: hy + 8)]) }, with: .color(LessonInk.ink))
        var y = r.minY + top + 58, tip: CGPoint?
        for (i, mark) in marks.enumerated() {
            let k = clamp(f - Double(i)), h = markHeight(mark, r.width)
            if k > 0 {
                let year = mark.year < 0 ? "\(-mark.year) \(en ? "BC" : "a.C.")" : "\(mark.year)", size = fit(year, 50, 13, least: 9)
                LessonBrush.write(g, year, x, y + 1 + (13 - size) / 2, 999, size, color: LessonInk.muted)
                LessonBrush.box(LessonBrush.fade(g, clamp(k * 4)), CGRect(x: x + 56, y: y, width: 2.5, height: (h - 10) * ease(k * 3)), 1.2, i == current ? LessonInk.mint : Color(white: 0.36))
                tip = LessonBrush.write(g, mark.fact, x + 70, y, w - 72, 14, clamp(k * 1.7 - 0.2), weight: .medium) ?? tip
            }
            y += h
        }
        return tip ?? (p < 1 ? CGPoint(x: hx, y: hy + 4) : nil)
    }

    private static func points(_ g: GraphicsContext, _ title: String, _ items: [String], _ r: CGRect, _ p: Double) -> CGPoint? {
        let first = title.isEmpty ? 0 : 1, n = items.count + first, x = r.minX + margin, w = inner(r.width)
        var y = r.minY + top, tip: CGPoint?
        if first == 1 {
            tip = LessonBrush.write(g, title, x, y - 2, w, 19, part(p, 0, n, 0.1), weight: .light)
            y += LessonBrush.height(title, w, 19, .light) + 12
        }
        for (i, item) in items.enumerated() {
            let k = part(p, i + first, n, 0.1)
            if k > 0 {
                LessonBrush.star(LessonBrush.fade(g, clamp(k * 5)), x + 5, y + 8, 6)
                tip = LessonBrush.write(g, item, x + 24, y, w - 24, 14, clamp(k * 1.1 - 0.1), color: LessonInk.body) ?? tip
            }
            y += pointHeight(item, r.width)
        }
        return tip
    }

    private static func steps(_ g: GraphicsContext, _ items: [String], _ r: CGRect, _ p: Double) -> CGPoint? {
        let n = items.count, x = r.minX + margin, w = inner(r.width)
        var y = r.minY + top, tip: CGPoint?
        for (i, item) in items.enumerated() {
            let k = part(p, i, n, 0.1)
            if i > 0, k > 0 { rule(g, x + 34, y - 7, x + w, y - 7) }
            LessonBrush.write(g, "\(i + 1)", x, y - 5, 30, 26, clamp(k * 6), weight: .light, color: i == n - 1 ? LessonInk.mint : LessonInk.ink)
            tip = LessonBrush.write(g, item, x + 34, y, w - 34, 14, clamp(k * 1.3 - 0.2), color: LessonInk.body) ?? tip
            y += stepHeight(item, r.width)
        }
        return tip
    }

    private static func compare(_ g: GraphicsContext, _ sides: [String], _ rows: [[String]], _ r: CGRect, _ p: Double) -> CGPoint? {
        let x = r.minX + margin, w = inner(r.width), first = 78.0, cell = (w - first - 6) / 2, n = rows.count + 1
        var tip: CGPoint?
        for (i, side) in sides.enumerated() {
            let at = x + first + Double(i) * (cell + 6), k = clamp(part(p, 0, n, 0.1) * 2 - Double(i))
            guard k > 0 else { continue }
            LessonBrush.box(LessonBrush.fade(g, k), CGRect(x: at, y: r.minY + top - 4, width: cell, height: 28), 9, .white.opacity(i == 0 ? 0.17 : 0.05))
            let size = fit(side, cell - 10, 13, .medium, least: 10)
            tip = middle(g, short(side, cell - 10, size, .medium), at + cell / 2, r.minY + top + 10 - size * 0.62, size, k, weight: .medium) ?? tip
        }
        var y = r.minY + top + 34
        for (i, row) in rows.enumerated() {
            let k = part(p, i + 1, n, 0.1), h = rowHeight(row, r.width)
            if k > 0 {
                if i > 0 { rule(g, x, y, x + w, y) }
                for (j, text) in row.enumerated() {
                    let width = j == 0 ? first - 6 : cell - 6, all = LessonBrush.lines(text, width, 13)
                    var line = y + (h + 1 - Double(all.count) * 13 * 1.32) / 2
                    let reveal = clamp(k * 3 - Double(j))
                    for one in all {
                        if j == 0 { tip = LessonBrush.write(g, one, x, line, 999, fit(one, width, 13, least: 9), reveal, color: LessonInk.muted) ?? tip }
                        else { tip = middle(g, one, x + first + (cell + 6) * (Double(j) - 0.5) - 3, line, fit(one, width, 13, least: 9), reveal) ?? tip }
                        line += 13 * 1.32
                    }
                }
            }
            y += h
        }
        return tip
    }

    private static func likeness(_ g: GraphicsContext, _ rows: [[String]], _ r: CGRect, _ p: Double) -> CGPoint? {
        LessonCards.analogy(g, rows.map { $0.map { LessonPair(pt: $0, en: $0) } }, r, p, false)
    }

    private static func ideas(_ g: GraphicsContext, _ center: String, _ branches: [String], _ r: CGRect, _ p: Double, _ now: Double) -> CGPoint? {
        let cx = r.midX, cy = r.minY + top + 88, n = branches.count, left = r.minX + margin, right = r.maxX - margin
        let places: [(CGPoint, Double)] = branches.enumerated().map { i, text in
            let w = LessonBrush.width(short(text, 122, 13, .medium), 13, .medium) + 22
            if n == 4 { return (CGPoint(x: i % 2 == 0 ? left + w / 2 : right - w / 2, y: cy + (i < 2 ? -66 : 66)), w) }
            return (CGPoint(x: i == 0 ? cx : i == 1 ? left + w / 2 : right - w / 2, y: cy + (i == 0 ? -66 : 66)), w)
        }
        var tip: CGPoint?
        for (i, (at, w)) in places.enumerated() {
            let k = part(clamp(p * 1.3 - 0.3), i, n, 0.2)
            guard k > 0 else { continue }
            let e = ease(k * 2), end = CGPoint(x: lerp(cx, at.x, e), y: lerp(cy, at.y, e))
            rule(g, cx, cy, end.x, end.y, .white.opacity(0.25), 1.3)
            if k < 0.5 { tip = end }
            if k >= 1 { let u = (now * 0.45 + Double(i) / Double(n)).truncatingRemainder(dividingBy: 1); LessonBrush.dot(g, lerp(cx, at.x, u), lerp(cy, at.y, u), 2.2, LessonInk.mint) }
            let shown = clamp(k * 3 - 1)
            if shown > 0 {
                LessonBrush.box(LessonBrush.fade(g, shown), CGRect(x: at.x - w / 2, y: at.y - 15, width: w, height: 30), 10, Color(white: 0.165))
                tip = middle(g, short(branches[i], 122, 13, .medium), at.x, at.y - 8, 13, clamp(k * 2 - 1), weight: .medium) ?? tip
            }
        }
        let size = fit(center, 170, 21, .light, least: 13), text = short(center, 170, size, .light), w = LessonBrush.width(text, size, .light) + 36
        let core = CGRect(x: cx - w / 2, y: cy - 23, width: w, height: 46), shade = LessonBrush.fade(g, ease(p * 5))
        LessonBrush.box(shade, core, 14, Color(.sRGB, red: 0.05, green: 0.165, blue: 0.12))
        shade.stroke(Path(roundedRect: core, cornerRadius: 14, style: .continuous), with: .color(LessonInk.mint), lineWidth: 1.3)
        middle(g, text, cx, cy - size * 0.64, size, clamp(p * 6 - 1), weight: .light)
        return tip
    }

    // MARK: números

    private static func figures(_ g: GraphicsContext, _ items: [LessonBoard.Figure], _ r: CGRect, _ p: Double, _ en: Bool) -> CGPoint? {
        let n = items.count, w = inner(r.width) / Double(n)
        var tip: CGPoint?
        for (i, item) in items.enumerated() {
            let k = part(p, i, n, 0.2), x = r.minX + margin + Double(i) * w + (i > 0 ? 12 : 0), room = w - (i > 0 ? 18 : 8)
            guard k > 0 else { continue }
            if i > 0 { rule(g, x - 12, r.minY + top, x - 12, r.minY + top + 58) }
            func text(_ v: Double) -> String { item.prefix + number(v, final: item.value, en) + item.unit }
            let size = fit(text(item.value), room, n > 2 ? 30 : 32, .light, least: 14), now = text(item.value * ease(k * 1.3))
            LessonBrush.write(g, now, x, r.minY + top - 6 + (32 - size) * 0.7, 999, size, weight: .light, color: i == 0 ? LessonInk.mint : LessonInk.ink)
            if k < 1 { tip = CGPoint(x: x + LessonBrush.width(now, size, .light) + 8, y: r.minY + top + 12) }
            LessonBrush.write(g, item.label, x, r.minY + top + 34, room, 12, clamp(k * 2 - 0.5), color: LessonInk.muted)
        }
        return tip
    }

    private static func bars(_ g: GraphicsContext, _ items: [LessonBoard.Bar], _ r: CGRect, _ p: Double) -> CGPoint? {
        let n = items.count, x = r.minX + margin, w = inner(r.width), most = items.map(\.value).max() ?? 1, ticks = 62
        var tip: CGPoint?
        for (i, item) in items.enumerated() {
            let k = part(p, i, n, 0.3), y = r.minY + top + Double(i) * 48, color = i == 0 ? LessonInk.mint : Color(white: 0.86), f = item.value / most * ease(k)
            guard k > 0 else { continue }
            let written = short(item.written, 175, 13), room = w - LessonBrush.width(written, 13) - 12
            LessonBrush.write(g, short(item.name, room, 14), x, y - 2, 999, 14, clamp(k * 3))
            LessonBrush.write(g, written, x + w, y - 1, 999, 13, clamp(k * 2 - 1), color: LessonInk.muted, align: .trailing)
            ruler(g, x, y + 20, w, 15, ticks) { u, j in (u <= f + 0.001 || j == 0 ? color : .white.opacity(0.12), 1) }
            if k < 1 { tip = CGPoint(x: x + w * f, y: y + 27) }
        }
        return tip
    }

    private static func curve(_ g: GraphicsContext, _ from: String, _ to: String, _ value: String, _ note: String, _ values: [Double], _ r: CGRect, _ p: Double) -> CGPoint? {
        let x = r.minX + margin, w = inner(r.width), bottom = r.maxY - 34, high = r.height - top - 88 + (note.isEmpty ? 20 : 0)
        let low = min(0, values.min() ?? 0), most = max(low + 0.0001, values.max() ?? 1), q = ease(p * 1.4 - 0.3)
        let size = fit(value, w, 32, .light, least: 15)
        LessonBrush.write(g, short(value, w, size, .light), x, r.minY + top - 7 + (32 - size) * 0.7, 999, size, clamp(p * 3 - 0.4), weight: .light)
        LessonBrush.write(g, short(note, w, 12), x, r.minY + top + 31, 999, 12, clamp(p * 3 - 1), color: LessonInk.muted)
        func at(_ i: Double) -> CGPoint {
            let k = min(values.count - 2, Int(i)), v = lerp(values[k], values[k + 1], i - Double(k))
            return CGPoint(x: x + w * i / Double(values.count - 1), y: bottom - (v - low) / (most - low) * high)
        }
        rule(g, x, bottom, x + w, bottom)
        let last = Double(values.count - 1) * q, line = (0...max(1, Int(90 * q))).map { at(last * Double($0) / Double(max(1, Int(90 * q)))) }
        if q > 0, let end = line.last {
            g.fill(Path { shape in shape.move(to: CGPoint(x: x, y: bottom)); line.forEach { shape.addLine(to: $0) }; shape.addLine(to: CGPoint(x: end.x, y: bottom)); shape.closeSubpath() },
                   with: .linearGradient(Gradient(colors: [LessonInk.mint.opacity(0.19), LessonInk.mint.opacity(0)]), startPoint: CGPoint(x: 0, y: bottom - high), endPoint: CGPoint(x: 0, y: bottom)))
            LessonBrush.line(g, line, LessonInk.mint, 2.4)
            LessonBrush.dot(g, end.x, end.y, 4, LessonInk.mint)
        }
        LessonBrush.write(g, short(from, 140, 12), x, bottom + 9, 999, 12, color: LessonInk.muted)
        LessonBrush.write(g, short(to, 140, 12), x + w, bottom + 9, 999, 12, color: LessonInk.muted, align: .trailing)
        return q < 1 ? line.last : nil
    }

    private static func sum(_ g: GraphicsContext, _ steps: [LessonBoard.Step], _ r: CGRect, _ p: Double) -> CGPoint? {
        let n = steps.count, x0 = r.minX + margin, w = inner(r.width)
        var y = r.minY + top - 2, tip: CGPoint?
        for (i, step) in steps.enumerated() {
            let k = part(p, i, n, 0.08), h = sumHeight(step, r.width), middleLine = (tall(step) ? 46.0 : 28.0)
            if k > 0 {
                func wide(_ s: Double) -> Double {
                    step.terms.reduce(0) { all, term in
                        switch term {
                        case .text(let t): all + LessonBrush.width(t, 22 * s, .light) + 5
                        case .fraction(let a, let b): all + max(LessonBrush.width(a, 18 * s, .light), LessonBrush.width(b, 18 * s, .light)) + 13
                        }
                    }
                }
                let scale = min(1, w / wide(1)), color = i == n - 1 ? LessonInk.mint : k < 1 ? LessonInk.ink : Color(white: 0.72)
                if i > 0 { rule(g, x0, y - 6, x0 + w, y - 6) }
                var x = x0, left = clamp(k * 1.6) * Double(step.terms.count)
                for term in step.terms {
                    let v = clamp(left); left -= 1
                    switch term {
                    case .text(let t):
                        let size = 22 * scale
                        let pen = LessonBrush.write(g, t, x, y + middleLine / 2 - size * 0.64, 999, size, v, weight: .light, color: color)
                        if v > 0, v < 1 { tip = pen ?? tip }
                        x += LessonBrush.width(t, size, .light) + 5
                    case .fraction(let a, let b):
                        let size = 18 * scale, width = max(LessonBrush.width(a, size, .light), LessonBrush.width(b, size, .light)) + 8
                        middle(g, a, x + width / 2, y + 20 - size * 1.15, size, v, weight: .light, color: color)
                        if v > 0 { rule(g, x, y + 23, x + width * v, y + 23, color, 1.4) }
                        middle(g, b, x + width / 2, y + 25, size, v, weight: .light, color: color)
                        if v > 0, v < 1 { tip = CGPoint(x: x + width * v, y: y + 23) }
                        x += width + 5
                    }
                }
                if !step.note.isEmpty { tip = LessonBrush.write(g, step.note, x0, y + middleLine + 1, w, 12, clamp(k * 2 - 1), color: LessonInk.muted) ?? tip }
            }
            y += h
        }
        return tip
    }

    // MARK: desenho

    private static func layers(_ g: GraphicsContext, _ names: [String], _ r: CGRect, _ p: Double) -> CGPoint? {
        let n = names.count, big = 70.0, cx = r.minX + margin + big, cy = r.minY + top + big, band = big / (Double(n) + 0.35), f = clamp(p * 1.05) * Double(n), current = p >= 1 ? n - 1 : min(n - 1, Int(f))
        let x = cx + big + 20, w = r.maxX - margin - x, row = min(36, 140 / Double(n)), y0 = cy - row * Double(n) / 2, grays = [0.9, 0.66, 0.46, 0.31]
        var tip: CGPoint?
        for j in names.indices {
            let k = clamp(f - Double(j)), radius = band * (Double(n - 1 - j) + 0.85), on = j == current, color = on ? LessonInk.mint : Color(white: grays[j % 4])
            guard k > 0 else { continue }
            let ring = radius - band * 0.35
            if k >= 0.5 { g.stroke(Path(ellipseIn: CGRect(x: cx - ring, y: cy - ring, width: ring * 2, height: ring * 2)), with: .color(color), lineWidth: band * 0.74) }
            else { g.stroke(Path { $0.addArc(center: CGPoint(x: cx, y: cy), radius: ring, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * ease(k * 2)), clockwise: false) }, with: .color(color), style: StrokeStyle(lineWidth: band * 0.74, lineCap: .butt)) }
            let y = y0 + Double(j) * row
            if j > 0 { rule(g, x, y, x + w, y) }
            LessonBrush.dot(g, x + 4, y + row / 2, 3.4, color)
            let h = LessonBrush.height(names[j], w - 16, 13)
            tip = LessonBrush.write(g, names[j], x + 16, y + (row - h) / 2 + 1, w - 16, 13, clamp(k * 1.6 - 0.2), color: on ? LessonInk.ink : LessonInk.body) ?? tip
        }
        return tip
    }

    private static func code(_ g: GraphicsContext, _ lines: [String], _ focus: Int?, _ output: String, _ r: CGRect, _ p: Double, _ en: Bool) -> CGPoint? {
        let x = r.minX + margin, w = inner(r.width), n = lines.count, h = Double(n) * 18 + 16
        let size = min(12.5, (w - 24) / (Double(lines.map(\.count).max() ?? 1) * 0.602)), step = size * 0.602
        func mono(_ text: String, _ x: Double, _ y: Double, _ color: Color, _ size: Double, bold: Bool = false) {
            g.draw(Text(verbatim: text).font(.system(size: size, weight: bold ? .bold : .regular, design: .monospaced)).foregroundStyle(color), at: CGPoint(x: x, y: y + 7), anchor: .leading)
        }
        LessonBrush.box(g, CGRect(x: x - 4, y: r.minY + top - 6, width: w + 8, height: h), 10, Color(white: 0.04))
        let f = clamp(p * (output.isEmpty ? 1.02 : 1.25)) * Double(n), words: Set<String> = ["def", "return", "for", "in", "if", "else", "print", "import", "from", "let", "var", "func", "while", "const", "function", "class", "SELECT", "FROM", "WHERE"]
        var tip: CGPoint?
        for (i, line) in lines.enumerated() {
            let k = clamp(f - Double(i)), y = r.minY + top + 2 + Double(i) * 18
            guard k > 0 else { continue }
            if focus == i, p > 0.9 {
                LessonBrush.box(g, CGRect(x: x - 4, y: y - 2, width: w + 8, height: 18), 4, LessonInk.mint.opacity(0.12))
                LessonBrush.box(g, CGRect(x: x - 4, y: y - 2, width: 2.5, height: 18), 1, LessonInk.mint)
            }
            mono("\(i + 1)", x + 3, y, Color(white: 0.36), 11)
            let shown = String(line.prefix(Int((Double(line.count) * k).rounded(.up))))
            var at = x + 24, rest = Substring(shown)
            while let hit = rest.firstMatch(of: /#.*|\/\/.*|"[^"]*"?|'[^']*'?|\w+|\s+|[^\w\s]/), !hit.0.isEmpty {
                let text = String(hit.0), quote = text.hasPrefix("\"") || text.hasPrefix("'")
                mono(text, at, y, text.hasPrefix("#") || text.hasPrefix("//") ? LessonInk.muted : quote ? LessonInk.mint : words.contains(text) ? LessonInk.ink : Color(white: 0.68), size, bold: words.contains(text))
                at += step * Double(text.count); rest = rest[hit.range.upperBound...]
            }
            if k < 1 { tip = CGPoint(x: at + 4, y: y + 7) }
        }
        if !output.isEmpty, p > 0.8 {
            let label = en ? "Result" : "Resultado", y = r.minY + top + h + 1, k = clamp(p * 5 - 4)
            LessonBrush.write(g, label, x, y, 100, 12, k, color: LessonInk.muted)
            mono(String(output.prefix(Int((Double(output.count) * k).rounded(.up)))), x + LessonBrush.width(label, 12) + 10, y + 1, LessonInk.mint, min(12.5, (w - 80) / (Double(output.count) * 0.602)))
        }
        return tip
    }

    private static func place(_ g: GraphicsContext, _ name: String, _ what: String, _ latitude: Double, _ longitude: Double, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool) -> CGPoint? {
        let k = ease(p * 1.5), z = ease(p * 1.7 - 0.5), radius = lerp(88, 300, z), c = CGPoint(x: r.midX, y: r.minY + lerp(r.height / 2 + 4, 98, z))
        var inside = g; inside.clip(to: Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 14, style: .continuous))
        globe(inside, c, radius, lerp(10, latitude, k), longitude - (1 - k) * 115, borders: z)
        inside.fill(Path(CGRect(x: r.minX, y: r.maxY - 104, width: r.width, height: 104)), with: .linearGradient(Gradient(stops: [.init(color: LessonInk.card.opacity(0), location: 0), .init(color: LessonInk.card.opacity(0.92), location: 0.6)]), startPoint: CGPoint(x: 0, y: r.maxY - 104), endPoint: CGPoint(x: 0, y: r.maxY)))
        inside.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: 46)), with: .linearGradient(Gradient(colors: [LessonInk.card.opacity(0.94), LessonInk.card.opacity(0)]), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.minY + 46)))
        let pin = clamp(p * 4 - 2.2), w = inner(r.width), size = fit(name, w, 30, .light, least: 15), h = LessonBrush.height(what, w, 13)
        if pin > 0 {
            let a = (now * 0.6).truncatingRemainder(dividingBy: 1), ring = 5 + 16 * a
            LessonBrush.fade(g, (1 - a) * pin).stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)), with: .color(LessonInk.mint), lineWidth: 1.5)
            LessonBrush.dot(g, c.x, c.y, 7 * pin, Color(.sRGB, red: 0.016, green: 0.09, blue: 0.06)); LessonBrush.dot(g, c.x, c.y, 5 * pin, LessonInk.mint)
        }
        var tip = LessonBrush.write(g, short(name, w, size, .light), r.minX + margin, r.maxY - h - 50 + (30 - size) * 0.7, 999, size, clamp(p * 4 - 2.4), weight: .light)
        tip = LessonBrush.write(g, what, r.minX + margin, r.maxY - h - 11, w, 13, clamp(p * 3 - 2), color: LessonInk.body) ?? tip
        return tip ?? (p < 0.6 ? c : nil)
    }

    private static func globe(_ g: GraphicsContext, _ c: CGPoint, _ R: Double, _ latitude: Double, _ longitude: Double, borders: Double) {
        let a = latitude * .pi / 180, b = longitude * .pi / 180, ca = cos(a), sa = sin(a), cb = cos(b), sb = sin(b)
        func seen(_ v: LessonWorld.Point) -> (x: Double, y: Double, z: Double) {
            let x = v.x * cb - v.z * sb, z = v.x * sb + v.z * cb
            return (x, v.y * ca - z * sa, v.y * sa + z * ca)
        }
        LessonBrush.glow(g, c.x, c.y, R * 0.96, R * 1.12, .white, 0.14)
        let round = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        var g = g; g.clip(to: round)
        g.fill(round, with: .radialGradient(Gradient(colors: [Color(white: 0.115), Color(white: 0.034)]), center: CGPoint(x: c.x - R * 0.35, y: c.y - R * 0.4), startRadius: R * 0.1, endRadius: R))
        var land = Path()
        for shape in LessonWorld.land {
            let points = shape.map(seen)
            guard points.contains(where: { $0.z > 0 }) else { continue }
            // O que está atrás do horizonte encosta na borda, e o recorte esconde.
            land.addLines(points.map { q in
                let m = q.z < 0 ? 1.02 / max(0.0001, hypot(q.x, q.y)) : 1
                return CGPoint(x: c.x + q.x * m * R, y: c.y - q.y * m * R)
            })
            land.closeSubpath()
        }
        g.fill(land, with: .color(Color(white: 0.243))); g.stroke(land, with: .color(Color(white: 0.53)), style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))
        if borders > 0 {
            var lines = Path()
            for shape in LessonWorld.borders {
                var on = false
                for q in shape.map(seen) {
                    let point = CGPoint(x: c.x + q.x * R, y: c.y - q.y * R)
                    if q.z > 0.02 { if on { lines.addLine(to: point) } else { lines.move(to: point) }; on = true } else { on = false }
                }
            }
            g.stroke(lines, with: .color(Color(white: 0.43).opacity(borders)), lineWidth: 0.8)
        }
        g.fill(round, with: .radialGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.63)]), center: CGPoint(x: c.x - R * 0.3, y: c.y - R * 0.35), startRadius: R * 0.3, endRadius: R))
    }

    // MARK: prontos

    private static func gradient(_ g: GraphicsContext, _ r: CGRect, _ p: Double, _ en: Bool) -> CGPoint? {
        let x = r.minX + margin, w = inner(r.width), y = r.minY + top + 34, h = 94.0
        func f(_ u: Double) -> Double { 0.1 + 2.3 * pow(u - 0.68, 2) + 0.05 * sin(u * 17) }
        func at(_ u: Double) -> CGPoint { CGPoint(x: x + u * w, y: y + h - f(u) * h * 0.72) }
        var walk = [0.06]
        for _ in 0..<11 { let u = walk[walk.count - 1]; walk.append(clamp(u - (f(u + 0.001) - f(u - 0.001)) / 0.002 * 0.05)) }
        let k = clamp(p * 2.5), line = (0...max(1, Int(80 * k))).map { at(Double($0) / 80) }
        LessonBrush.line(g, line, Color(white: 0.86), 2)
        let u = clamp(p * 1.7 - 0.7) * Double(walk.count - 1), i = min(walk.count - 2, Int(u)), here = lerp(walk[i], walk[i + 1], ease(u - Double(i))), ball = at(here)
        if p > 0.4 {
            for j in 0...i { let q = at(walk[j]); LessonBrush.dot(g, q.x, q.y - 6, 2.6, LessonInk.mint.opacity(0.4)) }
            LessonBrush.dot(g, ball.x, ball.y - 8, 7, LessonInk.mint)
        }
        LessonBrush.write(g, "\(Int((f(here) / f(walk[0]) * 100).rounded()))%", x, r.minY + top - 7, 120, 32, clamp(p * 3 - 0.8), weight: .light)
        LessonBrush.write(g, en ? "error" : "de erro", x + 82, r.minY + top + 9, 90, 12, clamp(p * 3 - 1), color: LessonInk.muted)
        LessonBrush.write(g, "\(en ? "try" : "tentativa") \(1 + Int(u.rounded()))", x + w, r.minY + top + 9, 120, 12, clamp(p * 3 - 1), color: LessonInk.muted, align: .trailing)
        return p < 0.4 ? line.last : nil
    }

    private static func dna(_ g: GraphicsContext, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool) -> CGPoint? {
        let x = r.minX + margin + 4, w = inner(r.width) - 8, cy = r.minY + top + 54
        func y(_ u: Double, _ s: Double) -> Double { cy + sin(u * 9.5 + now * 0.9 + s * .pi) * 40 }
        for i in 0..<Int(22 * p) {
            let u = (Double(i) + 0.5) / 22, at = x + u * w, a = y(u, 0), b = y(u, 1), m = (a + b) / 2, v = 0.25 + 0.5 * abs(sin(u * 9.5 + now * 0.9)), on = i % 4 == 0
            rule(g, at, a, at, m, on ? LessonInk.mint : Color(white: 0.86).opacity(v), 3)
            rule(g, at, m, at, b, on ? LessonInk.mint.opacity(0.62) : Color(white: 0.57).opacity(v), 3)
        }
        for s in [0.0, 1] {
            for i in 0..<Int(90 * p) {
                let u = Double(i) / 90, near = 0.5 + 0.5 * cos(u * 9.5 + now * 0.9 + s * .pi)
                rule(g, x + u * w, y(u, s), x + (u + 1 / 90) * w, y(u + 1 / 90, s), LessonInk.ink.opacity(0.3 + 0.7 * near), 2.5 + 3 * near)
            }
        }
        LessonBrush.write(g, en ? "Four letters in pairs: A with T, C with G." : "Quatro letras em pares: A com T, C com G.", r.minX + margin, r.maxY - 25, inner(r.width), 12, clamp(p * 3 - 2), color: LessonInk.muted)
        return p < 1 ? CGPoint(x: x + p * w, y: y(p, 0)) : nil
    }

    private static func solar(_ g: GraphicsContext, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool) -> CGPoint? {
        let cx = r.midX, cy = r.minY + top + 72, gold = Color(.sRGB, red: 0.957, green: 0.925, blue: 0.847)
        let planets: [(name: String, year: Double, far: Double, size: Double, gray: Double)] = [
            (en ? "Mercury" : "Mercúrio", 0.241, 26, 2.6, 0.55), (en ? "Venus" : "Vênus", 0.615, 44, 4, 0.86), (en ? "Earth" : "Terra", 1, 64, 4.4, 1), (en ? "Mars" : "Marte", 1.881, 84, 3.4, 0.67), (en ? "Jupiter" : "Júpiter", 11.86, 112, 8.5, 0.78), (en ? "Saturn" : "Saturno", 29.46, 142, 7, 0.68)]
        LessonBrush.glow(LessonBrush.fade(g, clamp(p * 4)), cx, cy, 2, 30, gold, 0.8)
        var tip: CGPoint?, bodies: [(Double, () -> Void)] = [(cy, { LessonBrush.dot(g, cx, cy, 10 * clamp(p * 5), gold) })]
        for (i, planet) in planets.enumerated() {
            let k = ease(part(p, i, planets.count, 0.4))
            guard k > 0 else { continue }
            func at(_ a: Double) -> CGPoint { CGPoint(x: cx + cos(a) * planet.far, y: cy + sin(a) * planet.far * 0.47) }
            LessonBrush.line(g, (0...Int(60 * k)).map { at(-Double.pi / 2 + Double($0) / 60 * 2 * .pi) }, .white.opacity(0.15), 1)
            if k < 1 { tip = at(-Double.pi / 2 + 2 * .pi * k) }
            let here = at(Double(i) * 1.9 + now * 1.5 / planet.year), shown = LessonBrush.fade(g, k)
            bodies.append((here.y, {
                LessonBrush.dot(shown, here.x, here.y, planet.size, i == 2 ? LessonInk.mint : Color(white: planet.gray))
                if i == 5 { var ring = shown; ring.translateBy(x: here.x, y: here.y); ring.rotate(by: .radians(-0.35)); ring.stroke(Path(ellipseIn: CGRect(x: -12, y: -4, width: 24, height: 8)), with: .color(Color(white: 0.86).opacity(0.6)), lineWidth: 1.6) }
                if i == 2 {
                    let w = LessonBrush.width(planet.name, 12, .medium) + 12
                    LessonBrush.box(shown, CGRect(x: here.x - w / 2, y: here.y + 9, width: w, height: 18), 6, LessonInk.card.opacity(0.88))
                    middle(shown, planet.name, here.x, here.y + 10, 12, 1, weight: .medium)
                }
            }))
        }
        for body in bodies.sorted(by: { $0.0 < $1.0 }) { body.1() }
        LessonBrush.write(g, en ? "Orbits follow the real pace. Distances don't." : "As voltas seguem o ritmo real. As distâncias, não.", r.minX + margin, r.maxY - 25, inner(r.width), 12, clamp(p * 3 - 2), color: LessonInk.muted)
        return tip
    }

    private static func engine(_ g: GraphicsContext, _ r: CGRect, _ p: Double, _ now: Double, _ en: Bool) -> CGPoint? {
        let cx = r.minX + margin + 62, head = r.minY + top + 12, W = 62.0, crank = 22.0, rod = 62.0
        let turn = (p < 1 ? p * 4 : now * 0.5).truncatingRemainder(dividingBy: 2) * 2 * .pi, stroke = Int(turn / .pi) % 4, q = turn.truncatingRemainder(dividingBy: .pi) / .pi
        let cy = head + 146, py = cy - (crank * cos(turn) + sqrt(rod * rod - pow(crank * sin(turn), 2))), mx = cx + crank * sin(turn), my = cy - crank * cos(turn)
        let s = LessonBrush.fade(g, clamp(p * 5)), steel = Color(white: 0.86), dark = Color(white: 0.55)
        let gas: (Color, Double) = [(.white, 0.10), (.white, 0.10 + 0.22 * q), (LessonInk.mint, 0.55 * (1 - q)), (.white, 0.16 * (1 - q))][stroke]
        LessonBrush.box(s, CGRect(x: cx - W / 2 + 3, y: head + 4, width: W - 6, height: max(0, py - 14 - head - 4)), 3, gas.0.opacity(gas.1))
        if stroke == 2, q < 0.45 { LessonBrush.star(s, cx, head + 16, 13 * (1 - q * 1.6)) }
        LessonBrush.line(s, [CGPoint(x: cx - W / 2, y: head + 86), CGPoint(x: cx - W / 2, y: head), CGPoint(x: cx + W / 2, y: head), CGPoint(x: cx + W / 2, y: head + 86)], dark, 5)
        for (d, open) in [(-15.0, stroke == 0), (15, stroke == 3)] {
            let y = head + (open ? 9 : 1)
            rule(s, cx + d, head - 12 + (open ? 8 : 0), cx + d, y, steel, 3); rule(s, cx + d - 8, y + 1, cx + d + 8, y + 1, open ? LessonInk.mint : steel, 4)
        }
        s.stroke(Path(ellipseIn: CGRect(x: cx - crank - 1, y: cy - crank - 1, width: crank * 2 + 2, height: crank * 2 + 2)), with: .color(Color(white: 0.23)), lineWidth: 9)
        rule(s, cx, py, mx, my, Color(white: 0.66), 8)
        LessonBrush.box(s, CGRect(x: cx - W / 2 + 4, y: py - 13, width: W - 8, height: 27), 5, steel)
        rule(s, cx - W / 2 + 6, py - 6, cx + W / 2 - 6, py - 6, dark, 2)
        LessonBrush.dot(s, cx, py + 3, 4, LessonInk.card); LessonBrush.dot(s, mx, my, 6, LessonInk.mint); LessonBrush.dot(s, cx, cy, 4, steel)
        let x = r.minX + margin + 142, names = en
            ? [("Intake", "air and fuel come in"), ("Compression", "the piston squeezes it"), ("Power", "the spark pushes it down"), ("Exhaust", "the smoke goes out")]
            : [("Admissão", "entra ar com combustível"), ("Compressão", "o pistão aperta a mistura"), ("Explosão", "a faísca empurra o pistão"), ("Escape", "a fumaça sai")]
        for (i, name) in names.enumerated() {
            let on = i == stroke, v = p < 1 ? clamp(p * 4 - Double(i)) : 1, y = r.minY + top + 6 + Double(i) * 43
            LessonBrush.box(LessonBrush.fade(g, clamp(v * 3)), CGRect(x: x, y: y, width: 2.5, height: 30), 1.2, on ? LessonInk.mint : Color(white: 0.3))
            LessonBrush.write(g, name.0, x + 12, y - 2, 160, 14, v, weight: .medium, color: on ? LessonInk.ink : LessonInk.muted)
            LessonBrush.write(g, name.1, x + 12, y + 16, 180, 12, v, color: LessonInk.muted)
        }
        return p < 1 ? CGPoint(x: mx, y: my) : nil
    }
}
