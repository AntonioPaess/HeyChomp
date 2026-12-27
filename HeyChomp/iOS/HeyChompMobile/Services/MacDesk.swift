import Foundation
import UIKit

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

    /// Tirar o pedido do iCloud é o que faz o Mac parar.
    func stopMac(_ kind: Conversation.Kind, saying: Bool = true) {
        guard let work = macWork.removeValue(forKey: kind) else { return }
        desk.drop(work.ask.id); desk.kick()
        if saying { append(ChatMessage(speaker: .notice, text: tr("Você parou a resposta.", "You stopped the reply."), date: .now), to: kind) }
    }

    func serveDesk() {
        desk.onNews = { [weak self] in self?.takeReplies() }
        takeReplies()
    }

    /// Com o app aberto: rápido enquanto o Mac trabalha, quase parado no resto do tempo.
    func keepDesk() async {
        guard usesCloud else { return }
        await desk.run { [weak self] in .seconds(self?.macWork.isEmpty == false ? 1.5 : 60) }
    }

    /// O iOS dá uns segundos depois que a pessoa sai: dá para o pedido partir e uma resposta curta voltar.
    func finishDesk() async {
        while usesCloud, !macWork.isEmpty, UIApplication.shared.applicationState == .background, UIApplication.shared.backgroundTimeRemaining > 6 {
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

    func takeReplies() {
        guard canReadArchive else { return }
        var works: [Conversation.Kind: MacWork] = [:]
        for ask in desk.asks.values.sorted(by: { $0.date < $1.date }) where ask.from == Self.device {
            // O bot ou o projeto foi apagado enquanto o Mac trabalhava.
            guard let kind = kind(of: ask) else { desk.drop(ask.id); continue }
            let reply = desk.replies[ask.id], known = Set(conversation(kind).messages.map(\.id))
            for line in reply?.lines ?? [] {
                guard let id = UUID(uuidString: line.id), !known.contains(id) else { continue }
                let speaker: Speaker = line.isNotice ? .notice : line.bot.flatMap(UUID.init(uuidString:)).map { .bot($0) } ?? line.agent.flatMap(Agent.init(rawValue:)).map { .agent($0) } ?? .notice
                // O que é só chamada de ferramenta não vira resposta, a não ser que a pessoa tenha pedido código.
                let isMachine = !line.isNotice && !PlainReply.asksForCode(ask.text) && PlainReply.readable(line.text).isEmpty
                fresh.insert(id)
                append(ChatMessage(id: id, speaker: speaker, text: isMachine ? tr("Não consegui responder a este pedido. Peça de novo.", "I couldn't answer this request. Ask again.") : line.text, date: line.date, by: line.by, remote: true), to: kind)
            }
            if let reply, reply.isOver {
                if let problem = reply.problem, let id = UUID(uuidString: ask.id), !known.contains(id) { append(ChatMessage(id: id, speaker: .notice, text: problem, date: .now), to: kind) }
                // Entregue e guardado aqui: sai do iCloud.
                desk.drop(ask.id); lastFromMac = kind
                tell(CloudRing.words(kind.agent?.name ?? title(of: kind), needs: false, AppLanguage.english).title, reply.problem ?? reply.lines.last?.text ?? "", kind)
            } else {
                let work = MacWork(ask: ask, reply: reply)
                if let permit = work.permits.first, !(macWork[kind]?.permits.contains(permit) ?? false) {
                    lastFromMac = kind
                    tell(CloudRing.words(kind.agent?.name ?? title(of: kind), needs: true, AppLanguage.english).title, permit.title, kind)
                    Haptics.warning()
                }
                works[kind] = work
            }
        }
        if works != macWork { macWork = works }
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
    func takePush() async -> Bool {
        guard usesCloud, cloud.isOn else { return false }
        // O app pode ter sido aberto só para isto, e então já havia assinatura.
        if listening == nil { listening = AppLanguage.english }
        await desk.round()
        // Outra conferência pode ter trazido a resposta antes; o aviso daqui leva meio segundo para aparecer.
        try? await Task.sleep(for: .seconds(1.5))
        return await Alerts.dropPushes()
    }

    /// A pessoa tocou no aviso.
    func openPush() async -> Conversation.Kind? {
        if let waiting = macWork.first(where: { !$0.value.permits.isEmpty })?.key { return waiting }
        await desk.round()
        return macWork.first { !$0.value.permits.isEmpty }?.key ?? lastFromMac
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
