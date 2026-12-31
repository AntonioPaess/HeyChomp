import Foundation
import UIKit
import UserNotifications

/// Um pedido que está com o Mac.
struct MacWork: Equatable {
    var ask: CloudAsk
    var reply: CloudReply?
    /// As permissões que a pessoa ainda não respondeu.
    var permits: [CloudReply.Permit] { (reply?.permits ?? []).filter { ask.answers[$0.id] == nil } }
}

/// Pedidos que o iPhone faz ao Mac pelo iCloud da pessoa: o Mac trabalha com as IAs dele e devolve.
extension AppModel {
    static func desk(_ folder: String, _ store: any CloudStore) -> CloudDesk { CloudDesk(store: store, url: JSONFile<CloudDesk.Memory>(folder + "pedidos").url) }
    private static let deviceKey = "pedidos.aparelho"
    /// Só este iPhone recebe a resposta do que ele pediu.
    static let device: String = {
        if let known = UserDefaults.standard.string(forKey: deviceKey) { return known }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: deviceKey)
        return new
    }()

    /// A equipe, os bots e os projetos trabalham no Mac. Um Mac de antes da 185 só atende bots e a Ada.
    func canUseMac(_ kind: Conversation.Kind) -> Bool {
        guard cloud.isOn, cloud.offer?.asks == true else { return false }
        switch kind { case .bot, .project, .agent(.ada): return true; case .agent, .chat, .team: return cloud.offer?.team == true }
    }
    func runsOnMac(_ kind: Conversation.Kind) -> Bool { canUseMac(kind) && conversation(kind).staysHere != true }
    /// O que é só deste iPhone fica nele, mesmo com o Mac ligado.
    func place(_ text: String, _ kind: Conversation.Kind) -> Errand.Place { runsOnMac(kind) ? Errand.place(text, in: kind, chosen: conversation(kind).model != nil) : .here }
    func goesToMac(_ text: String, _ kind: Conversation.Kind) -> Bool { place(text, kind) != .here }
    /// Um bot sem o Mac não tem pasta nem ferramentas; a equipe tem as do iPhone.
    func canAnswerHere(_ kind: Conversation.Kind) -> Bool { kind == .team || kind.agent != nil }
    func isBusy(_ kind: Conversation.Kind) -> Bool { macWork[kind] != nil || thinking == kind || (!runsOnMac(kind) && thinking != nil) }

    /// Onde a conversa responde: neste iPhone, ou no Mac com um modelo (vazio é o de cada bot).
    func choose(_ kind: Conversation.Kind, here: Bool, model: BotModelRef?) {
        if !archive.conversations.contains(where: { $0.kind == kind }) { archive.conversations.append(Conversation(kind: kind, thread: Self.newThread(kind))) }
        guard let at = archive.conversations.firstIndex(where: { $0.kind == kind }) else { return }
        archive.conversations[at].staysHere = here ? true : nil
        archive.conversations[at].model = here ? nil : model
    }

    /// `healthHere`: a parte de saúde está sendo respondida aqui ao mesmo tempo. Devolve a fala da pessoa.
    @discardableResult func askMac(_ raw: String, in kind: Conversation.Kind, healthHere: Bool = false) -> UUID? {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20_000))
        guard !text.isEmpty, macWork[kind] == nil else { return nil }
        let talk = conversation(kind), question = ChatMessage(speaker: .person, text: text, date: .now)
        append(question, to: kind)
        var ask = CloudAsk(from: Self.device, text: text, model: talk.model, english: AppLanguage.english)
        switch kind {
        case .bot(let id): ask.bot = id.uuidString; ask.project = project(of: id)?.id.uuidString
        case .project(let id): ask.project = id.uuidString
        case .agent(let agent), .chat(let agent, _): ask.agent = agent.rawValue
        case .team: break
        }
        ask.talk = self.talk(of: kind); ask.line = question.id.uuidString
        ask.healthHere = healthHere ? true : nil
        // No grupo a conversa é a do Mac; em particular ela mora aqui e vai junto.
        switch kind {
        case .project, .team: break
        case .agent, .bot, .chat:
            ask.history = talk.shareable.suffix(20).map { .init(who: $0.speaker == .person ? "Usuário" : nil, text: String($0.text.prefix(4000))) }
        }
        macWork[kind] = MacWork(ask: ask)
        // A hora em que o aviso faz sentido: a pessoa acabou de pedir algo que pode demorar.
        if PrivateCloud.isAvailable { Task { if await Alerts.status() == .notDetermined { await Alerts.request() } } }
        desk.put(ask); desk.kick()
        return question.id
    }

    func answerMac(_ permit: String, in kind: Conversation.Kind, allow: Bool) {
        guard var work = macWork[kind], work.permits.contains(where: { $0.id == permit }) else { return }
        work.ask.answers[permit] = allow
        macWork[kind] = work
        desk.put(work.ask); desk.kick()
    }

    // MARK: O que começou no Mac

    /// O que ele faz agora. Sem notícia por dez minutos, pode ter sido desligado.
    var macWorks: [MacNow.Work] { macNow.map { $0.isFresh() ? $0.works : [] } ?? [] }
    /// O que espera a pessoa e ela ainda não respondeu aqui.
    var macNeeds: [MacNow.Need] { (macNow?.needs ?? []).filter { need in saidHere[need.id] == nil && Date.now.timeIntervalSince(macNow?.date ?? .now) < 12 * 3600 } }
    func macNeeds(_ kind: Conversation.Kind) -> [MacNow.Need] { macNeeds.filter { self.kind(of: $0) == kind } }
    func macWork(at kind: Conversation.Kind) -> MacNow.Work? { macWork[kind] == nil ? macWorks.first { self.kind(talk: $0.talk) == kind } : nil }
    func kind(of need: MacNow.Need) -> Conversation.Kind? { need.talk.flatMap { kind(talk: $0) } ?? (need.permit.bot ?? need.permit.agent).flatMap { kind(who: $0) } }

    /// Uma permissão respondida em qualquer tela.
    func answerPermit(_ id: String, allow: Bool) {
        if let kind = macWork.first(where: { $0.value.permits.contains { $0.id == id } })?.key { answerMac(id, in: kind, allow: allow); return }
        guard let now = macNow, let need = now.needs.first(where: { $0.id == id }), need.sealed != true, saidHere[id] == nil else { return }
        saidHere[id] = .now
        desk.put(MacSay(mac: now.mac, permit: id, allow: allow)); desk.kick()
    }
    /// Do aviso ou do Watch, com o app fechado: só termina depois de a resposta sair daqui.
    func answerNotice(_ id: String, allow: Bool) async {
        func isOpen() -> Bool { macWork.values.contains { $0.permits.contains { $0.id == id } } || macNeeds.contains { $0.id == id } }
        if !isOpen() { await desk.round() }
        guard isOpen() else { return Alerts.late() }
        answerPermit(id, allow: allow)
        await desk.round()
    }
    /// As permissões abertas, das duas origens, para o Watch.
    func permits() -> [SnapshotPermit]? {
        func made(_ permit: CloudReply.Permit, sealed: Bool = false) -> SnapshotPermit {
            let bot = permit.bot.flatMap(UUID.init(uuidString:)).flatMap { self.bot($0) }
            return SnapshotPermit(id: permit.id, title: permit.title, place: permit.place, text: sealed ? Self.sealedText : [permit.reason, permit.detail ?? permit.summary].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n").prefix(3000).description,
                                  agent: permit.agent.flatMap(Agent.init(rawValue:)), bot: bot.map { .init(id: $0.id, name: $0.name, color: $0.color, trait: $0.trait) }, isSealed: sealed)
        }
        let all = macWork.values.sorted { $0.ask.date < $1.ask.date }.flatMap(\.permits).map { made($0) } + macNeeds.map { made($0.permit, sealed: $0.sealed == true) }
        return all.isEmpty ? nil : Array(all.prefix(5))
    }
    static var sealedText: String { tr("Este pedido pode falar de saúde, e saúde não passa pelo iCloud. Responda no Mac.", "This request may mention health, and health never goes through iCloud. Answer on your Mac.") }

    func takeNow() {
        let news = desk.nows.values.max { $0.date < $1.date }
        // Este iPhone também recebe de volta o que ele mesmo pediu: a resposta já dada não reabre o cartão.
        let open = Set(news?.needs.map(\.id) ?? []), kept = saidHere.filter { open.contains($0.key) && Date.now.timeIntervalSince($0.value) < 300 }
        if kept != saidHere { saidHere = kept }
        guard news != macNow else { return }
        let old = macNow
        macNow = news
        let known = Set(old?.needs.map(\.id) ?? [])
        if UIApplication.shared.applicationState == .active, !open.subtracting(known).isEmpty { Haptics.warning() }
        closeNotices()
        // Quem começou ou terminou tem fala nova na conversa.
        if old?.works.map(\.id) != news?.works.map(\.id) || old?.done != news?.done { Task { await talks.sync() } }
    }

    // MARK: Keep Awake do Mac

    func takePower() {
        // Com dois Macs, vale o que falou por último.
        let power = desk.powers.values.max { $0.date < $1.date }
        if power != macPower { macPower = power }
        let late = desk.wishes.values.filter { $0.isLate() }
        if !late.isEmpty { desk.dropWishes(late.map(\.id)) }
        let wish = desk.wishes.values.max { $0.date < $1.date }
        if wish != powerWish {
            if powerWish != nil, wish == nil, late.isEmpty { Haptics.success() }
            powerWish = wish
        }
    }
    /// Um pedido de cada vez: o novo substitui o que o Mac ainda não viu.
    func wantPower(_ act: PowerWish.Act, _ plan: AwakePlan) {
        guard let macPower else { return }
        dropPowerWish()
        let wish = PowerWish(mac: macPower.mac, act: act, plan: plan)
        powerWish = wish
        desk.put(wish); desk.kick()
    }
    func dropPowerWish() { powerWish = nil; desk.dropWishes(Array(desk.wishes.keys)); desk.kick() }

    private static let noticedKey = "permissoes.avisadas"
    private var openPermits: [(permit: CloudReply.Permit, kind: Conversation.Kind?, sealed: Bool)] {
        macWork.flatMap { kind, work in work.permits.map { ($0, kind, false) } } + macNeeds.map { ($0.permit, kind(of: $0), $0.sealed == true) }
    }
    /// Um aviso por permissão, com a resposta nele mesmo. Vale no iPhone e no Watch.
    func noticePermits() {
        guard UIApplication.shared.applicationState != .active else { return }
        let told = Set(UserDefaults.standard.stringArray(forKey: Self.noticedKey) ?? []), open = openPermits
        for item in open where !told.contains(item.permit.id) { Alerts.permit(item.permit, talk: item.kind.map(Self.address) ?? "", sealed: item.sealed) }
        UserDefaults.standard.set(open.map(\.permit.id), forKey: Self.noticedKey)
    }
    /// Respondida em outro lugar: o aviso sai da tela.
    private func closeNotices() { let open = Set(openPermits.map(\.permit.id)); Task { await Alerts.dropPermits(except: open) } }

    /// Com o app aberto, a conversa do Mac chega em segundos.
    func keepTalks() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(macWorks.isEmpty && macWork.isEmpty ? 8 : 4))
            guard !Task.isCancelled else { return }
            if usesCloud, cloud.isOn { await talks.sync() }
        }
    }
    /// A conversa mais recente com alguém da equipe, tenha começado aqui ou no Mac.
    func latest(_ agent: Agent) -> Conversation.Kind {
        archive.conversations.filter { $0.kind.agent == agent && !$0.messages.isEmpty }.max { ($0.messages.last?.date ?? .distantPast) < ($1.messages.last?.date ?? .distantPast) }?.kind ?? .agent(agent)
    }

    /// Tirar o pedido do iCloud é o que faz o Mac parar.
    func stopMac(_ kind: Conversation.Kind, saying: Bool = true) {
        guard let work = macWork.removeValue(forKey: kind) else { return }
        desk.drop(work.ask.id); desk.kick()
        Task { sendWaiting() }
        if saying { append(ChatMessage(speaker: .notice, text: tr("Você parou a resposta.", "You stopped the reply."), date: .now), to: kind) }
    }

    func serveDesk() {
        desk.onNews = { [weak self] in self?.takeNow(); self?.takePower(); self?.takeReplies() }
        // Uma ligação de quando o app fechou no meio não volta a tocar.
        for call in desk.calls.values where call.from == Self.device { desk.dropCall(call.id) }
        takeNow(); takePower(); takeReplies()
    }

    /// Com o app aberto: rápido enquanto o Mac trabalha, quase parado no resto do tempo.
    func keepDesk() async {
        try? await UNUserNotificationCenter.current().setBadgeCount(0)
        guard usesCloud else { return }
        await desk.run { [weak self] in .seconds(self.map { $0.macWork.isEmpty && $0.macWorks.isEmpty && $0.macNeeds.isEmpty && $0.powerWish == nil } == false ? 1.5 : 8) }
    }

    /// O iOS dá uns segundos depois que a pessoa sai: dá para o pedido partir e uma resposta curta voltar.
    func finishDesk() async {
        while usesCloud, !macWork.isEmpty || powerWish != nil, UIApplication.shared.applicationState == .background, UIApplication.shared.backgroundTimeRemaining > 6 {
            await desk.round()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func kind(of ask: CloudAsk) -> Conversation.Kind? {
        if let talk = ask.talk { return kind(talk: talk) }
        if let agent = ask.agent { return Agent(rawValue: agent).map { .agent($0) } }
        if let bot = ask.bot { return UUID(uuidString: bot).flatMap { self.bot($0) == nil ? nil : .bot($0) } }
        return ask.project.flatMap(UUID.init(uuidString:)).flatMap { project($0) == nil ? nil : .project($0) }
    }

    /// A resposta sem o que o modelo escreveu para uma ferramenta. Código e chaves comuns ficam guardados enquanto
    /// `PlainReply` limpa o resto. Vazia quando só havia conteúdo interno.
    private static func prose(_ text: String) -> String {
        var kept: [String] = []
        func hold(_ part: Substring) -> String { kept.append(String(part)); return "\u{E000}x\(kept.count - 1)\u{E001}" }
        let brace = "\u{E002}", end = "\u{E003}x"
        var masked = text.replacing(/(?m)^[ \t]*```[\s\S]*?(?:```|\z)/) { PlainReply.readable(String($0.output)).isEmpty ? "" : hold($0.output) }
        masked = masked.replacing(/`[^`\n]+`/) { hold($0.output) }
        // Entre aspas, para o JSON que tem um objeto vazio dentro continuar válido.
        masked = masked.replacing(/\{\s*\}/) { "\"" + hold($0.output) + "\"" }
        // Em JSON, depois da chave vem uma aspa. "{nome: valor}" é texto.
        masked = masked.replacing(/\{(?!\s*["'“])/, with: brace)
        var clean = PlainReply.readable(masked + "\n\n" + end)
        // Um JSON que não fecha leva junto tudo o que vem depois: aí a limpeza é por parágrafo.
        if clean.hasSuffix(end) { clean.removeLast(end.count) }
        else { clean = masked.components(separatedBy: "\n\n").map(PlainReply.readable).filter { !$0.isEmpty }.joined(separator: "\n\n") }
        for (index, part) in kept.enumerated().reversed() {
            let mark = "\u{E000}x\(index)\u{E001}"
            clean = clean.replacingOccurrences(of: "\"" + mark + "\"", with: part.hasPrefix("{") ? part : "\"" + part + "\"").replacingOccurrences(of: mark, with: part)
        }
        clean = clean.replacingOccurrences(of: brace, with: "{").trimmingCharacters(in: .whitespacesAndNewlines)
        return PlainReply.readable(clean).isEmpty ? "" : clean
    }

    /// "Como configuro as notificações?" não pede código. "Configurar" só conta quando a pessoa pede o arquivo.
    private static func wantsCode(_ asked: String) -> Bool {
        let plain = asked.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let file = /\b(?:arquivos?|files?)\s+(?:(?:d[eao]s?|of)\s+)?config|\bconfig\w*\s+files?\b|\bconfig\.\w|\b(?:mostr|mand|envi|escrev|ger|cri|show|send|write|give|generat|creat)\w*\s+(?:me\s+)?(?:(?:[oa]s?|uma?|meu|minha|the|my)\s+)?configs?\b/
        return plain.firstMatch(of: file) != nil || PlainReply.asksForCode(plain.replacing(/\bconfig\w*/, with: ""))
    }

    /// O que a pessoa lê. Avisos, e o JSON ou código que ela pediu, passam como vieram.
    private static func shown(_ line: CloudReply.Line, asked: String) -> String {
        guard !line.isNotice, !wantsCode(asked) else { return line.text }
        let text = prose(line.text)
        return text.isEmpty ? tr("Não consegui responder a este pedido. Peça de novo.", "I couldn't answer this request. Ask again.") : text
    }

    func takeReplies() {
        guard canReadArchive else { return }
        var works: [Conversation.Kind: MacWork] = [:]
        for ask in desk.asks.values.sorted(by: { $0.date < $1.date }) where ask.from == Self.device {
            // O bot ou o projeto foi apagado enquanto o Mac trabalhava.
            guard let kind = kind(of: ask) else { desk.drop(ask.id); continue }
            let reply = desk.replies[ask.id], known = Set(conversation(kind).messages.map(\.id))
            for line in reply?.lines ?? [] {
                guard let id = UUID(uuidString: line.id) else { continue }
                let text = Self.shown(line, asked: ask.text)
                if known.contains(id) {
                    // A sincronização das conversas pode ter trazido esta fala antes, como o modelo escreveu.
                    if text != line.text, let talk = archive.conversations.firstIndex(where: { $0.kind == kind }), let at = archive.conversations[talk].messages.firstIndex(where: { $0.id == id && $0.text == line.text }) { archive.conversations[talk].messages[at].text = text }
                    continue
                }
                let speaker: Speaker = line.isNotice ? .notice : line.bot.flatMap(UUID.init(uuidString:)).map { .bot($0) } ?? line.agent.flatMap(Agent.init(rawValue:)).map { .agent($0) } ?? .notice
                fresh.insert(id)
                append(ChatMessage(id: id, speaker: speaker, text: text, date: line.date, by: line.by, remote: true), to: kind)
            }
            if let reply, reply.isOver {
                if let problem = reply.problem, let id = UUID(uuidString: ask.id), !known.contains(id) { append(ChatMessage(id: id, speaker: .notice, text: problem, date: .now), to: kind) }
                // Entregue e guardado aqui: sai do iCloud.
                desk.drop(ask.id); lastFromMac = kind
                tell(CloudRing.words(kind.agent?.name ?? title(of: kind), needs: false, AppLanguage.english).title, reply.problem ?? reply.lines.last.map { Self.shown($0, asked: ask.text) } ?? "", kind)
            } else {
                let work = MacWork(ask: ask, reply: reply)
                if let permit = work.permits.first, !(macWork[kind]?.permits.contains(permit) ?? false) {
                    lastFromMac = kind
                    Haptics.warning()
                }
                works[kind] = work
            }
        }
        if works != macWork { macWork = works; closeNotices(); sendWaiting() }
        if works.values.contains(where: { !$0.permits.isEmpty }) { noticePermits() }
    }

    // MARK: Avisos com o app fechado

    /// Pede à Apple os avisos do Mac enquanto a sincronização está ligada.
    func keepListening() async {
        guard PrivateCloud.isAvailable else { return }
        guard cloud.isOn else {
            if listening != nil { listening = nil; await PrivateCloud.stopListening() }
            return
        }
        let english = AppLanguage.english
        guard listening != english else { return }
        UIApplication.shared.registerForRemoteNotifications()
        do { try await PrivateCloud.listen(english: english); listening = english } catch {}
    }

    /// O aviso acordou o app: busca a resposta e troca o texto fixo pelo nome de quem respondeu.
    /// `rang`: o aviso tocou para a pessoa. O silencioso só traz a conversa e o widget.
    func takePush(rang: Bool = true) async -> Bool {
        try? await UNUserNotificationCenter.current().setBadgeCount(0)
        guard usesCloud, cloud.isOn else { return false }
        // O app pode ter sido aberto só para isto, e então já havia assinatura.
        if listening == nil { listening = AppLanguage.english }
        let before = macNow
        await desk.round()
        await talks.sync()
        if rang {
            noticePermits()
            if let done = macNow?.done, done.id != UserDefaults.standard.string(forKey: "pronto.avisado"), Date.now.timeIntervalSince(done.date) < 900, macWorks.isEmpty, let kind = kind(talk: done.talk) {
                UserDefaults.standard.set(done.id, forKey: "pronto.avisado"); lastFromMac = kind
                tell(CloudRing.words(done.name, needs: false, AppLanguage.english).title, done.text ?? tr("Abra a conversa para ler.", "Open the chat to read it."), kind)
            }
        } else { return macNow != before }
        // Outra conferência pode ter trazido a resposta antes; o aviso daqui leva meio segundo para aparecer.
        try? await Task.sleep(for: .seconds(1.5))
        return await Alerts.dropPushes()
    }

    /// A pessoa tocou no aviso.
    func openPush() async -> Conversation.Kind? {
        if let waiting = macWork.first(where: { !$0.value.permits.isEmpty })?.key { return waiting }
        await desk.round()
        return macWork.first { !$0.value.permits.isEmpty }?.key ?? macNeeds.first.flatMap { kind(of: $0) } ?? lastFromMac
    }

    /// Só avisa com o app fora da tela. Em silêncio quando o aviso da Apple já faz o som.
    private func tell(_ title: String, _ text: String, _ kind: Conversation.Kind) {
        guard UIApplication.shared.applicationState == .background else { return }
        Alerts.mac(title: title, body: String(text.prefix(180)), talk: Self.address(kind), quiet: listening != nil)
    }

    static func address(_ kind: Conversation.Kind) -> String {
        switch kind { case .bot(let id): "bot/" + id.uuidString; case .project(let id): "project/" + id.uuidString; case .agent(let agent): "agent/" + agent.rawValue; case .team: "team"; case .chat(let agent, let id): "chat/\(agent.rawValue)/\(id.uuidString)" }
    }
    static func kind(at address: String) -> Conversation.Kind? {
        let parts = address.split(separator: "/").map(String.init)
        if parts.count == 3, parts[0] == "chat", let agent = Agent(rawValue: parts[1]), let id = UUID(uuidString: parts[2]) { return .chat(agent, id) }
        guard parts.count == 2 else { return address == "team" ? .team : nil }
        switch parts[0] {
        case "bot": return UUID(uuidString: parts[1]).map { .bot($0) }
        case "project": return UUID(uuidString: parts[1]).map { .project($0) }
        case "agent": return Agent(rawValue: parts[1]).map { .agent($0) }
        default: return nil
        }
    }
}
