import Foundation

/// Este arquivo também é compilado pelo iPhone, para a aula soar igual nos dois.

/// Os momentos que fazem barulho, em segundos da aula. `side` vai de -1 (esquerda) a 1 (direita).
struct LessonCues: Sendable {
    struct Cue: Sendable { let at: Double, who: LocalChatPersona, side: Double }
    var length: Double
    var lines: [Cue]
    /// Quando o buraco escapa do cartão, começa a sugar e engole tudo.
    var escapes: Double?, sucks = 0.0, returns = 0.0
    var flights: [Cue] = [], landings: [Cue] = []
    var flip: Double?
    var bites: [Cue] = []
}

/// A trilha inteira da aula numa gravação só: falas, gritos e efeitos já no lugar certo.
/// Os efeitos são calculados aqui; não há som gravado de ninguém.
enum LessonSoundtrack {
    static let rate = LessonTake.rate
    struct Mix: Sendable { var left: [Float], right: [Float] }

    static func render(_ cues: LessonCues, _ take: LessonTake) -> Mix {
        let count = Int(cues.length * rate)
        var mix = Mix(left: [Float](repeating: 0, count: count), right: [Float](repeating: 0, count: count))
        var duck = [Float](repeating: 1, count: count)
        func add(_ i: Int, _ value: Double, _ side: Double) {
            guard i >= 0, i < count else { return }
            mix.left[i] += Float(value * min(1, 1 - side * 0.7)); mix.right[i] += Float(value * min(1, 1 + side * 0.7))
        }
        /// Um som curto: `sound` recebe o tempo e devolve o valor.
        func burst(_ at: Double, _ lasts: Double, _ side: Double = 0, _ sound: (Double) -> Double) {
            let from = Int(at * rate)
            for i in 0..<Int(lasts * rate) { add(from + i, sound(Double(i) / rate), side) }
        }

        for (cue, clip) in zip(cues.lines, take.lines) {
            let from = Int(cue.at * rate), gain = level(clip, 0.13)
            for (i, sample) in clip.enumerated() { add(from + i, Double(sample) * gain, cue.side * 0.6) }
            // Os efeitos abaixam enquanto alguém fala.
            for i in max(0, from - 2400)..<max(max(0, from - 2400), min(count, from + clip.count + 2400)) { duck[i] = 0.42 }
        }

        // Cada mordida é uma fileira de estalos bem curtos; no fim, ele engole.
        for (k, cue) in cues.bites.enumerated() {
            for crack in 0..<5 {
                var seed = UInt64(k * 31 + crack + 3), low = 0.0
                burst(cue.at + Double(crack) * 0.026 + 0.012 * LessonMath.noise(Double(k + crack)), 0.05, cue.side) { t in
                    let noise = white(&seed); low += 0.45 * (noise - low)
                    return (low * 0.5 + (noise - low) * 0.12) * exp(-t * 85) * (crack == 0 ? 1 : 0.65)
                }
            }
            burst(cue.at, 0.09, cue.side) { t in 0.2 * sin(2 * .pi * 120 * t) * exp(-t * 45) }
        }
        if let last = cues.bites.last { burst(last.at + 0.42, 0.2, last.side) { t in 0.22 * sin(2 * .pi * (420 * t - 780 * t * t)) * sin(.pi * t / 0.2) } }

        if let escapes = cues.escapes {
            hole(cues, escapes, duck, count, add)
            burst(escapes, 0.16) { t in 0.3 * sin(2 * .pi * (260 * t + 2200 * t * t)) * exp(-t * 14) }
            var seed: UInt64 = 7
            // Pedaços da tela passando.
            for k in 0..<16 {
                let at = cues.sucks + 0.5 + (cues.returns - cues.sucks - 1.6) * Double(k) / 16, side = LessonMath.noise(Double(k)) * 2 - 1
                var low = 0.0, lower = 0.0
                burst(at, 0.38, side) { t in
                    let shape = sin(.pi * t / 0.38), cut = 0.08 + 0.3 * shape
                    low += cut * (white(&seed) - low); lower += 0.05 * (low - lower)
                    return (low - lower) * shape * shape * 0.32
                }
            }
            for cue in cues.flights { if let clip = take.shouts[cue.who] { shout(clip, cue, add) } }
            // Do outro lado: um sopro que abre e três notas.
            var air = 0.0
            burst(cues.returns + 0.25, 1.3) { t in air += 0.12 * (white(&seed) - air); return air * 0.4 * pow(1 - t / 1.3, 2) * min(1, t * 12) }
            for (i, note) in [392.0, 523.25, 659.25].enumerated() { burst(cues.returns + 0.35 + Double(i) * 0.12, 1.5) { t in 0.075 * sin(2 * .pi * note * t) * exp(-t * 3) * min(1, t * 80) } }
            for (i, cue) in cues.landings.enumerated() {
                let tone = 150.0 - Double(i) * 9
                burst(cue.at, 0.3, cue.side) { t in 0.5 * sin(2 * .pi * (46 * t + (tone - 46) * (1 - exp(-t * 24)) / 24)) * exp(-t * 13) }
            }
            if let flip = cues.flip { burst(flip, 0.42, cues.landings.last?.side ?? 0) { t in 0.13 * sin(2 * .pi * (230 * t + 420 * t * t) + 3 * sin(2 * .pi * 17 * t)) * exp(-t * 5) } }
        }
        // Segura os picos sem cortar.
        for i in 0..<count { mix.left[i] = tanh(mix.left[i] * 1.15) * 0.9; mix.right[i] = tanh(mix.right[i] * 1.15) * 0.9 }
        return mix
    }

    /// Deixa todas as vozes na mesma altura, sem estourar.
    private static func level(_ clip: [Float], _ goal: Double) -> Double {
        let loud = clip.filter { abs($0) > 0.01 }
        guard !loud.isEmpty else { return 0 }
        let power = sqrt(loud.reduce(0.0) { $0 + Double($1 * $1) } / Double(loud.count)), peak = Double(clip.reduce(0) { max($0, abs($1)) })
        return min(goal / max(power, 0.001), 0.85 / max(peak, 0.001))
    }
    private static func white(_ seed: inout UInt64) -> Double {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(seed >> 33) / Double(UInt64(1) << 30) - 1
    }

    /// O ronco: grave, cresce com o buraco e some de uma vez quando ele engole tudo.
    private static func hole(_ cues: LessonCues, _ escapes: Double, _ duck: [Float], _ count: Int, _ add: (Int, Double, Double) -> Void) {
        let from = Int(escapes * rate), to = min(count, Int(cues.returns * rate))
        guard from < to else { return }
        var seed: UInt64 = 99, low = 0.0, wind = 0.0, soft = 1.0, phase = 0.0
        for i in from..<to {
            let t = Double(i) / rate, grow = LessonMath.clamp((t - escapes) / (cues.returns - escapes)), swell = LessonMath.clamp((t - cues.returns + 0.75) / 0.75)
            let pull = LessonMath.clamp((t - cues.sucks) / 0.8), noise = white(&seed)
            low += (0.012 + 0.03 * grow + 0.05 * swell) * (noise - low)
            wind += (0.05 + 0.1 * grow) * (noise - wind)
            soft += 0.0006 * (Double(duck[i]) - soft)
            phase += 2 * .pi * (44 + 14 * grow + 46 * swell * swell) / rate
            let value = (0.17 * sin(phase) + 0.08 * sin(phase * 2.01)) * (0.35 + 0.65 * grow)
                + low * (0.5 + 0.9 * grow) + wind * 0.16 * pull * (0.7 + 0.3 * sin(t * 5))
            add(i, value * (1 + 0.7 * swell) * soft * min(1, (t - escapes) / 0.8) * min(1, Double(to - i) / 480), 0.25 * sin(t * 1.7))
        }
    }

    /// O grito cai de tom e se afasta para o centro enquanto a pessoa gira.
    private static func shout(_ clip: [Float], _ cue: LessonCues.Cue, _ add: (Int, Double, Double) -> Void) {
        let gain = level(clip, 0.17), from = Int(cue.at * rate), lasts = 1.7
        var at = 0.0
        for i in 0..<Int(lasts * rate) {
            let u = Double(i) / rate / lasts, k = Int(at)
            guard k + 1 < clip.count else { break }
            let f = at - Double(k), sample = Double(clip[k]) * (1 - f) + Double(clip[k + 1]) * f
            let value = sample * gain * pow(1 - u, 1.3), side = cue.side * (1 - u)
            add(from + i, value, side)
            for echo in 1...3 { add(from + i + Int(0.13 * Double(echo) * rate), value * pow(0.42, Double(echo)) * (0.4 + 0.6 * u), -side * 0.5) }
            at += 1.12 - 0.6 * u
        }
    }

    /// WAV de 16 bits na memória, pronto para o tocador do sistema.
    static func wav(_ mix: Mix) -> Data {
        var data = Data(capacity: 44 + mix.left.count * 4)
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(mix.left.count * 4), hz = UInt32(rate)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes); data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(2)); put(hz); put(hz * 4); put(UInt16(4)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for i in mix.left.indices { put(Int16(max(-1, min(1, mix.left[i])) * 32767)); put(Int16(max(-1, min(1, mix.right[i])) * 32767)) }
        return data
    }
}

/// As falas de uma aula, já gravadas na memória: 24 kHz, um canal, sem silêncio nas pontas.
struct LessonTake: Sendable {
    static let rate = 24_000.0
    var lines: [[Float]]
    /// O grito de cada um ao ser sugado. Falta de grito não atrapalha a aula.
    var shouts: [LocalChatPersona: [Float]] = [:]
    var online = false
    var durations: [Double] { lines.map { Double($0.count) / Self.rate } }

    static func trimmed(_ samples: [Float]) -> [Float] {
        guard let first = samples.firstIndex(where: { abs($0) > 0.008 }), let last = samples.lastIndex(where: { abs($0) > 0.008 }) else { return [] }
        return Array(samples[max(0, first - 480)...min(samples.count - 1, last + 1200)])
    }
    static func resampled(_ samples: [Float], from rate: Double) -> [Float] {
        guard rate != Self.rate, rate > 0, samples.count > 1 else { return samples }
        let step = rate / Self.rate
        return (0..<Int(Double(samples.count - 1) / step)).map { i in
            let at = Double(i) * step, k = Int(at), f = Float(at - Double(k))
            return samples[k] * (1 - f) + samples[k + 1] * f
        }
    }
}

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
