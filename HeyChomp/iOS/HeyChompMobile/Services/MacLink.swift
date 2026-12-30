import Foundation
import Observation
import UIKit

/// A ligação com o HeyChomp do Mac, do lado do iPhone: traz o uso de IA e, se a pessoa quiser, leva a saúde.
@MainActor
@Observable
final class MacLink {
    enum Phase: Equatable { case idle, talking, failed(String) }

    private(set) var pairing: LinkPairing?
    private(set) var usage: MacUsage?
    private(set) var phase = Phase.idle
    /// Só o que a pessoa ligou aqui. Desligar apaga a saúde do Mac no próximo encontro.
    var sharesHealth: Bool { didSet { UserDefaults.standard.set(sharesHealth, forKey: Self.healthKey); if !sharesHealth { owesErase = true }; Task { await sync() } } }

    @ObservationIgnored var health: @MainActor () -> HealthSnapshot? = { nil }
    @ObservationIgnored var movedAt: @MainActor () -> Date? = { nil }
    @ObservationIgnored private var isBusy = false
    @ObservationIgnored var onChange: @MainActor () -> Void = {}
    @ObservationIgnored private let file: JSONFile<MacUsage>
    @ObservationIgnored private var lastTry = Date.distantPast
    @ObservationIgnored private var owesErase: Bool { didSet { UserDefaults.standard.set(owesErase, forKey: Self.oweKey) } }
    private static let healthKey = "link.sharesHealth", oweKey = "link.owesErase"

    init(folder: String = "") {
        file = JSONFile(folder + "uso-do-mac")
        sharesHealth = UserDefaults.standard.bool(forKey: Self.healthKey)
        owesErase = UserDefaults.standard.bool(forKey: Self.oweKey)
        guard folder.isEmpty else { return }
        pairing = LinkKeychain.load()
        if pairing != nil { usage = file.load() }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "reviewMac") { pairing = LinkPairing(id: "teste", key: Data(), mac: "Mac de teste"); usage = .sample }
        #endif
    }

    var isLinked: Bool { pairing != nil }

    /// O código lido pela câmera. Só vale depois que o Mac responder com a mesma chave.
    func pair(_ code: String) async -> Bool {
        guard let found = LinkPairing(code: code) else { phase = .failed(tr("Este código não é do HeyChomp.", "This isn't a HeyChomp code.")); return false }
        phase = .talking
        do {
            let reply = try await DeviceLink.ask(LinkRequest(device: UIDevice.current.name), pairing: found)
            guard LinkKeychain.save(found) else { phase = .failed(tr("Não consegui guardar a ligação neste iPhone.", "I couldn't save the link on this iPhone.")); return false }
            pairing = found
            keep(reply)
            return true
        } catch { phase = .failed(Self.explain(error)); return false }
    }

    /// Ao abrir o app e ao puxar a tela. Sem o Mac por perto, fica o último resumo, com a hora dele.
    /// `quiet`: a conferida de meio em meio minuto, que não mexe na tela enquanto procura.
    func sync(now: Date = .now, force: Bool = true, quiet: Bool = false) async {
        guard let pairing, !isBusy, phase != .talking, !pairing.key.isEmpty, force || now.timeIntervalSince(lastTry) > 60 else { return }
        lastTry = now; isBusy = true; if !quiet { phase = .talking }
        defer { isBusy = false }
        let sent = sharesHealth ? health() : owesErase ? HealthSnapshot(device: UIDevice.current.name, readAt: .now, timeZone: TimeZone.current.identifier, sleepGoal: 0, stepGoal: 0) : nil
        do {
            let reply = try await DeviceLink.ask(LinkRequest(device: UIDevice.current.name, health: sent, movedAt: sharesHealth ? movedAt() : nil), pairing: pairing)
            // Trocou ou desligou enquanto a resposta vinha.
            guard self.pairing == pairing else { return }
            if reply.tookHealth, !sharesHealth { owesErase = false }
            keep(reply)
        } catch { if self.pairing == pairing, !quiet || phase == .talking { phase = .failed(Self.explain(error)) } }
    }

    func unlink() {
        LinkKeychain.clear()
        try? file.delete()
        pairing = nil; usage = nil; phase = .idle; owesErase = false
        if sharesHealth { sharesHealth = false; owesErase = false }
        onChange()
    }

    private func keep(_ reply: LinkReply) {
        phase = .idle
        guard let new = reply.usage else { return }
        var same = new; same.updatedAt = usage?.updatedAt ?? new.updatedAt
        let changed = same != usage
        usage = new
        // Só a hora mudou: nada a redesenhar no relógio nem a gravar.
        if changed { try? file.save(new); onChange() }
    }

    private static func explain(_ error: any Error) -> String {
        switch error as? LinkError {
        case .refused: tr("O Mac não reconheceu este iPhone. Ligue de novo pelo código.", "The Mac didn't recognize this iPhone. Link again with the code.")
        case .unreadable, .tooLarge: tr("Atualize o HeyChomp no Mac e no iPhone.", "Update HeyChomp on your Mac and iPhone.")
        default: tr("Não achei o Mac. Deixe os dois perto, com o Wi-Fi ligado e o HeyChomp aberto no Mac.", "I couldn't find the Mac. Keep both nearby, with Wi-Fi on and HeyChomp open on the Mac.")
        }
    }
}

#if DEBUG
private extension MacUsage {
    /// `-reviewMac YES`: números de teste para conferir o desenho. Não existe no app publicado.
    static var sample: MacUsage {
        let models = [Share(name: "Claude Opus", value: "R$ 31,20", part: 0.61, answers: 14, tokens: 812_000, id: "a"), Share(name: "GPT", value: "R$ 19,90", part: 0.39, answers: 22, tokens: 1_240_000, id: "b")]
        let bots = [Share(name: "Dev", value: "R$ 28,40", part: 0.56, answers: 12, tokens: 900_000, id: "1"), Share(name: "CTO", value: "R$ 15,10", part: 0.3, answers: 9, tokens: 520_000, id: "2"), Share(name: "QA", value: "R$ 7,60", part: 0.14, answers: 15, tokens: 610_000, id: "3")]
        let jobs = [Job(id: "1", title: "Corrigir o login que falha no Safari", who: "Dev", date: .now.addingTimeInterval(-3600), value: "R$ 4,10"), Job(id: "2", title: "Revisar a proposta de arquitetura", who: "CTO", date: .now.addingTimeInterval(-9000), value: "R$ 2,35")]
        let today = Calendar.current.startOfDay(for: .now), names = ["Codex", "Claude Code", "Antigravity"]
        let panes = ([nil] + names.map(Optional.some)).enumerated().flatMap { place, name in [1, 7, 30].map { days in
            let bars = (0..<(days == 1 ? 24 : days)).map { Int64((($0 * 5 + 3) % 9) * 4_200_000 / (place + 1)) }, total = bars.reduce(0, +)
            return Pane(days: days, provider: name, tokens: total, cost: "R$ \(total / 900_000),40", start: today.addingTimeInterval(Double(1 - days) * 86_400), bars: bars, costs: bars.map(Double.init),
                        shares: [Rank(name: names[0], tokens: total / 2), Rank(name: names[1], tokens: total * 2 / 5), Rank(name: names[2], tokens: total / 10)],
                        models: ["Claude Opus 5.5", "GPT-5.6", "Claude Sonnet 5.5", "Claude Haiku 5.5", "Gemini 4 Argon", "GPT-OSS 120B", "Gemini 3.8 Flash"].enumerated().map { Rank(name: $0.element, tokens: total / Int64($0.offset + 3)) }, projects: [Rank(name: "site-da-clinica", tokens: total / 2), Rank(name: "app", tokens: total / 5)])
        } }
        return MacUsage(updatedAt: .now.addingTimeInterval(-300), month: .now, total: "R$ 68,40", answers: 61, groups: [
            Group(id: "p", name: "Site da clínica", value: "R$ 51,10", part: 0.75, answers: 36, limit: "R$ 100", limitPart: 0.51, bots: bots, models: models, days: (0..<26).map { Double(($0 * 7) % 5) }, jobs: jobs),
            Group(id: "equipe", name: "", value: "R$ 17,30", part: 0.25, answers: 25, limit: nil, limitPart: nil, bots: [Share(name: "Chomp", value: "R$ 17,30", part: 1, answers: 25, tokens: 300_000, id: "c")], models: [models[1]], days: (0..<26).map { Double(($0 * 3) % 4) }, jobs: []),
        ], limits: [Limit(provider: "Claude Code", minutes: 300, scope: nil, used: 0.42, resetsAt: .now.addingTimeInterval(7200)), Limit(provider: "Claude Code", minutes: 10_080, scope: nil, used: 0.81, resetsAt: .now.addingTimeInterval(200_000)), Limit(provider: "Codex", minutes: 300, scope: nil, used: 0.12, resetsAt: .now.addingTimeInterval(9000))] + ["Gemini 4 Argon", "Gemini 3.8 Flash", "Claude Opus", "GPT-OSS 120B"].enumerated().map { Limit(provider: "Antigravity", minutes: nil, scope: $0.element, used: Double($0.offset) / 10, resetsAt: nil) }, panes: panes, working: [Work(provider: "Claude Code", project: "site-da-clinica")], readAt: .now.addingTimeInterval(-240))
    }
}
#endif
