import AppKit
import Combine
import SwiftUI

/// Os projetos do Mac no iCloud da pessoa.
extension ProjectBot {
    var cloud: CloudBot {
        CloudBot(id: id, name: name, job: job.rawValue, role: role, trait: look.trait.rawValue, paint: look.paint.rawValue, brief: brief,
                 model: model.map { BotModelRef(provider: $0.provider.rawValue, model: $0.model) }, passesTo: passesTo, differsFrom: differsFrom, asksFirst: asksFirst)
    }
    /// O acesso aos arquivos é decidido só neste Mac: bot que chega de fora começa perguntando sempre.
    mutating func take(_ new: CloudBot) {
        name = new.name; job = BotJob(rawValue: new.job) ?? job; role = new.role; brief = new.brief
        look = BotLook(trait: .init(rawValue: new.trait) ?? look.trait, paint: .init(rawValue: new.paint) ?? look.paint)
        if cloud.model != new.model { model = new.model.map { ModelRef(provider: ProviderID(rawValue: $0.provider), model: $0.model, account: nil) } }
        passesTo = new.passesTo; differsFrom = new.differsFrom; asksFirst = new.asksFirst
    }
}

extension Project {
    var cloud: CloudProject { CloudProject(id: id, name: name, about: about, bots: bots.map(\.cloud)) }
    mutating func take(_ new: CloudProject) {
        name = new.name; about = new.about
        let gone = Set(bots.map(\.id)).subtracting(new.bots.map(\.id))
        bots = new.bots.map { item in
            var bot = bots.first { $0.id == item.id } ?? ProjectBot(id: item.id)
            bot.take(item)
            return bot
        }
        entries.removeAll { $0.bot.map(gone.contains) ?? false }
    }
}

extension CloudSync {
    /// `nil` quando este app não foi assinado com o iCloud.
    static let mac: CloudSync? = PrivateCloud.isAvailable ? CloudSync(store: PrivateCloud(), url: PersonalData.directory.appendingPathComponent("Projects/icloud.json")) : nil

    /// Liga os projetos do Mac e confere a cada minuto, quando algo muda e quando o app volta para a frente.
    func serve(_ projects: ProjectsViewModel, models: @escaping @MainActor () -> [ModelRef]) {
        read = { [weak projects] _ in projects?.cloudProjects }
        apply = { [weak projects] keep, remove in projects?.takeCloud(keep, removing: remove) ?? false }
        offers = {
            let found = models()
            guard !found.isEmpty else { return nil }
            var seen: Set<BotModelRef> = []
            return CloudOffer(mac: PhoneLinkViewModel.macName, models: found.compactMap { model in
                let ref = BotModelRef(provider: model.provider.rawValue, model: model.model)
                return seen.insert(ref).inserted ? .init(ref: ref, title: BotEditor.title(model)) : nil
            }, asks: PhoneDesk.shared?.accepts, team: true, calls: LiveCall.shared.isReady)
        }
        projects.onDelete = { [weak self] in self?.deleted($0) }
        watching = [
            projects.$book.map { $0.projects.map(\.cloud) }.removeDuplicates().dropFirst().sink { [weak self] _ in self?.touch() },
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak self] _ in self?.touch() },
            Timer.publish(every: 60, tolerance: 15, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.touch() },
        ]
        if let desk = PhoneDesk.shared {
            watching.append(LiveCall.shared.$isReady.removeDuplicates().dropFirst().sink { [weak self] _ in self?.touch() })
            watching.append(desk.$accepts.removeDuplicates().dropFirst().sink { [weak self] _ in self?.touch() })
            watching.append($isOn.removeDuplicates().sink { on in if !on { desk.stop() } })
            desk.serve(isOn: { [weak self] in self?.isOn == true }, projects: { [weak self] in await self?.sync() })
        }
        touch()
    }
}

/// O iPhone pode pedir trabalho a este Mac, de qualquer lugar.
private struct PhoneAsksSwitch: View {
    let en: Bool
    @ObservedObject var desk: PhoneDesk
    var body: some View {
        Toggle(en ? "Requests from iPhone" : "Pedidos do iPhone", isOn: $desk.accepts).toggleStyle(.checkbox).font(.system(size: 12))
            .help(en ? "Your iPhone can ask this Mac's team and bots to work. Permissions work the same as here." : "Seu iPhone pode pedir trabalho à equipe e aos bots deste Mac. As permissões valem como aqui.")
    }
}

/// A linha "iCloud" em Ajustes.
struct CloudSetting: View {
    let en: Bool
    @ObservedObject var cloud: CloudSync
    @State private var stopping = false

    var body: some View {
        PageSetting(title: "iCloud", detail: cloud.status(en)) {
            if let desk = PhoneDesk.shared, cloud.isOn { PhoneAsksSwitch(en: en, desk: desk) }
            Button(cloud.isOn ? (en ? "Turn off…" : "Desligar…") : (en ? "Turn on" : "Ligar")) { if cloud.isOn { stopping = true } else { cloud.turnOn() } }.buttonStyle(IslandActionStyle(height: 28))
        }
        .confirmationDialog(en ? "Stop syncing with your other devices?" : "Parar de sincronizar com os outros aparelhos?", isPresented: $stopping) {
            Button(en ? "Only on this Mac" : "Só neste Mac") { Task { await cloud.turnOff() } }
            Button(en ? "Also erase from iCloud" : "Apagar também do iCloud", role: .destructive) { Task { await cloud.turnOff(erasing: true) } }
        } message: { Text(en ? "Everything stays saved on this Mac, and on your other devices too." : "Tudo continua salvo neste Mac, e nos seus outros aparelhos também.") }
    }
}
