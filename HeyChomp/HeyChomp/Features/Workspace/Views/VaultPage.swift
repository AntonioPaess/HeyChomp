import SwiftUI
import UniformTypeIdentifiers

/// Cofre: senhas e documentos cifrados neste Mac, contas ligadas, quem alcança o quê e os últimos acessos.
struct VaultPage: View {
    @ObservedObject var vault = VaultViewModel.shared
    @ObservedObject var log = AccessLog.shared
    @ObservedObject var projects = ProjectsViewModel.shared
    @ObservedObject var health = HealthViewModel.shared
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var calendar: CalendarViewModel
    let en: Bool
    let go: (AppSection) -> Void
    @State private var adding = false
    @State private var picking = false
    @State private var removing: VaultItem?
    @State private var settings = EngineHost.shared.settings
    @State private var note: String?
    @State private var healthAsk: (person: LocalChatPersona, reach: TeamReach)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: vault.isOpen ? "lock.open" : "lock").font(.system(size: 24, weight: .light)).frame(width: 64, height: 64).glassPanel(radius: 18).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(en ? "Vault" : "Cofre").font(.system(size: 44, weight: .thin)).accessibilityAddTraits(.isHeader)
                    Text(en ? "Stays on this Mac, encrypted. No agent reads what you keep here." : "Fica neste Mac, cifrado. Nenhum agente lê o que você guarda aqui.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                }
                Spacer(minLength: 0)
                if vault.isOpen { Button(en ? "Lock" : "Trancar") { vault.lock() }.buttonStyle(IslandActionStyle(height: 36)).fixedSize() }
            }
            VStack(spacing: PageGrid.gap) {
                PageRow(height: 112) {
                    figure(en ? "Documents" : "Documentos", vault.isOpen ? "\(vault.items.filter { $0.kind == .document }.count)" : "–", vault.isOpen ? "" : en ? "locked" : "trancado")
                    figure(en ? "Passwords" : "Senhas", vault.isOpen ? "\(vault.items.filter { $0.kind == .password }.count)" : "–", vault.isOpen ? "" : en ? "locked" : "trancado")
                    figure(en ? "Linked accounts" : "Contas ligadas", "\(accounts.count)", en ? "in the app" : "no app")
                    figure(en ? "Accesses today" : "Acessos hoje", "\(log.today())", en ? "by the team" : "da equipe")
                }
                PageRow(height: 300) { kept; reach }
                PageRow { linked; latest }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in for url in (try? result.get()) ?? [] { if !vault.addDocument(url) { break } } }
        .sheet(isPresented: $adding) { VaultPasswordForm(en: en) { vault.addPassword(title: $0, user: $1, secret: $2) } }
        .confirmationDialog(removing.map { (en ? "Delete " : "Apagar ") + $0.title + "?" } ?? "", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { item in
            Button(en ? "Delete" : "Apagar", role: .destructive) { vault.remove(item) }
        } message: { _ in Text(en ? "It leaves the vault for good. There is no copy." : "Sai do cofre de vez. Não há cópia.") }
        .onChange(of: vault.isOpen) { _, open in if !open { adding = false; picking = false; removing = nil } }
        .onDisappear { vault.lock() }
    }

    private func figure(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            Text(verbatim: value).font(.system(size: 38, weight: .thin)).monospacedDigit()
            Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).dashCard().accessibilityElement(children: .combine)
    }

    // MARK: Guardado

    private var kept: some View {
        PageCard(title: en ? "Kept" : "Guardado", spacing: 4) {
            if vault.isOpen {
                Menu { Button(en ? "Password" : "Senha") { adding = true }; Button(en ? "Document" : "Documento") { picking = true } } label: { Label(en ? "Add" : "Guardar", systemImage: "plus") }.menuStyle(.borderlessButton).fixedSize()
            }
        } content: {
            if let problem = vault.problem { Text(verbatim: words(problem)).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            if !vault.isOpen {
                VStack(spacing: 14) {
                    QuietNote(en ? "Open it with Touch ID or your Mac password. It locks again when you leave this page or after five minutes." : "Abra com o Touch ID ou a senha do Mac. Ele tranca de novo quando você sai da página ou depois de cinco minutos.").multilineTextAlignment(.center).frame(maxWidth: 300)
                    Button(en ? "Open the vault" : "Abrir o cofre") { Task { await vault.open(en) } }.buttonStyle(IslandActionStyle(primary: true, height: 36)).fixedSize()
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vault.items.isEmpty {
                QuietNote(en ? "Nothing yet. Keep a password or a document, like your passport or the rental contract." : "Nada ainda. Guarde uma senha ou um documento, como o passaporte ou o contrato do aluguel.").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) { ForEach(Array(vault.items.enumerated()), id: \.element.id) { at, item in row(item).pageLine(first: at == 0) } }
                }.frame(maxHeight: 420)
            }
        }
    }

    private func row(_ item: VaultItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind == .password ? "key" : "doc").font(.system(size: 14)).frame(width: 34, height: 34).background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title).font(.system(size: 14)).lineLimit(1)
                Text(verbatim: vault.shown == item.id ? item.secret ?? "" : [item.detail, item.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12, design: vault.shown == item.id ? .monospaced : .default)).foregroundStyle(CompanionStyle.muted).lineLimit(1).textSelection(.enabled)
            }
            Spacer(minLength: 4)
            if item.kind == .password {
                GlassIconButton(symbol: vault.shown == item.id ? "eye.slash" : "eye", label: vault.shown == item.id ? (en ? "Hide" : "Esconder") : (en ? "Show" : "Mostrar"), size: 28) { vault.shown = vault.shown == item.id ? nil : item.id }
                GlassIconButton(symbol: vault.copied == item.id ? "checkmark" : "doc.on.doc", label: en ? "Copy, cleared in one minute" : "Copiar, apagada em um minuto", size: 28) { vault.copy(item) }
            } else {
                GlassIconButton(symbol: "square.and.arrow.down", label: en ? "Save a copy" : "Salvar uma cópia", size: 28) { export(item) }
            }
            GlassIconButton(symbol: "trash", label: en ? "Delete" : "Apagar", size: 28) { removing = item }
        }
    }

    private func export(_ item: VaultItem) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = item.detail
        FilePanel.show(panel) { if let url = panel.url { _ = vault.export(item, to: url) } }
    }

    private func words(_ problem: VaultError) -> String {
        switch problem {
        case .noKey: en ? "I couldn't reach the vault key in this Mac's Keychain. Your files are still there; nothing was deleted." : "Não alcancei a chave do cofre no Keychain deste Mac. Os arquivos continuam lá; nada foi apagado."
        case .damaged: en ? "This file could not be opened. Nothing was changed." : "Não consegui abrir este arquivo. Nada foi mudado."
        case .tooBig: en ? "The limit is 50 MB for each document." : "O limite é de 50 MB por documento."
        case .disk: en ? "I couldn't read or write the file. Try again." : "Não consegui ler ou gravar o arquivo. Tente de novo."
        }
    }

    // MARK: Quem alcança o quê

    /// O que está ligado no Mac. Sem isso, ninguém alcança, qualquer que seja a escolha.
    struct Open { var health: Bool, calendar: Bool, github: Bool }
    static func reach(_ person: LocalChatPersona, _ data: TeamData, _ settings: EngineSettings, _ open: Open) -> TeamReach {
        if (data == .health && !open.health) || (data == .calendar && !open.calendar) || (data == .github && !open.github) { return .no }
        return TeamReach.current(person.rawValue, data, settings)
    }
    private static func word(_ reach: TeamReach, _ en: Bool) -> String { reach == .yes ? (en ? "yes" : "sim") : reach == .asks ? (en ? "asks" : "pede") : (en ? "no" : "não") }

    private var reach: some View {
        let people: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]
        let open = Open(health: health.snapshot != nil && health.teamUses, calendar: calendar.accessState == .fullAccess, github: chat.github.status.connected)
        return PageCard(title: en ? "Who reaches what" : "Quem alcança o quê", spacing: 4) {
            HStack(spacing: 0) {
                Text(en ? "Click to change" : "Clique para mudar").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                Spacer(minLength: 0)
                ForEach(people, id: \.self) { AgentRingAvatar(persona: $0, size: 26).frame(width: 46).help($0.title) }
            }
            HStack {
                Text(en ? "Passwords and documents" : "Senhas e documentos").lineLimit(1)
                Spacer(minLength: 4)
                Text(en ? "nobody, ever" : "ninguém, nunca").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }.pageLine()
            ForEach(TeamData.allCases, id: \.self) { data in
                HStack(spacing: 0) {
                    Text(verbatim: data.title(en)).lineLimit(1)
                    Spacer(minLength: 4)
                    ForEach(people, id: \.self) { cell($0, data, open) }
                }.pageLine()
            }
            QuietNote(note ?? (en ? "This is about reading. Changing, sending, deleting and spending keep asking you." : "Isto vale para ler. Mudar, enviar, apagar e gastar continuam perguntando a você.")).font(.system(size: 12))
        }
        .confirmationDialog(en ? "Let the team use your health data in chat?" : "Deixar a equipe usar sua saúde na conversa?", isPresented: Binding { healthAsk != nil } set: { if !$0 { healthAsk = nil } }, presenting: healthAsk) { ask in
            Button(en ? "Allow" : "Permitir") { health.letTeamUse(true); choose(ask.reach, .health, ask.person) }
        } message: { _ in Text(en ? "The answer comes from the AI you connected, outside this Mac. The data only goes when someone needs it to answer you." : "Quem responde é a IA que você conectou, fora deste Mac. O dado só vai quando alguém precisa dele para responder você.") }
    }

    private func cell(_ person: LocalChatPersona, _ data: TeamData, _ open: Open) -> some View {
        let value = Self.reach(person, data, settings, open)
        return Menu {
            Picker("", selection: Binding { value } set: { pick($0, data, person, open) }) {
                Text(en ? "Yes, reads directly" : "Sim, lê direto").tag(TeamReach.yes)
                Text(en ? "Asks first" : "Pede antes").tag(TeamReach.asks)
                Text(en ? "No" : "Não").tag(TeamReach.no)
            }.pickerStyle(.inline).labelsHidden()
        } label: {
            Text(verbatim: Self.word(value, en)).font(.system(size: 12, weight: value == .yes ? .medium : .regular))
                .foregroundStyle(value == .yes ? CompanionStyle.accent : value == .asks ? CompanionStyle.ink : CompanionStyle.muted.opacity(0.6))
                .frame(width: 40, height: 24).background(CompanionStyle.edge.opacity(value == .no ? 0.03 : 0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).frame(width: 46)
        .accessibilityLabel(person.title + ", " + data.title(en)).accessibilityValue(Self.word(value, en))
    }

    private func pick(_ reach: TeamReach, _ data: TeamData, _ person: LocalChatPersona, _ open: Open) {
        note = nil
        if reach != .no {
            if data == .health, !open.health {
                if health.snapshot == nil { note = en ? "No health data here yet. Link the iPhone on Rita's page first." : "Ainda não há dados de saúde aqui. Ligue o iPhone na página da Rita antes." } else { healthAsk = (person, reach) }
                return
            }
            if data == .calendar, !open.calendar { note = en ? "The calendar isn't connected. Allow it on Gantt's page first." : "A agenda não está ligada. Permita na página do Gantt antes."; return }
            if data == .github, !open.github { note = en ? "GitHub isn't connected. Connect it on Ada's page first." : "O GitHub não está conectado. Conecte na página da Ada antes."; return }
        }
        choose(reach, data, person)
    }
    private func choose(_ reach: TeamReach, _ data: TeamData, _ person: LocalChatPersona) {
        Task {
            if !(await EngineHost.shared.setReach(reach, data, for: person.rawValue)) { note = en ? "It applies now, but I couldn't save it. Check the free space." : "Já vale, mas não consegui salvar. Confira o espaço livre." }
            settings = EngineHost.shared.settings
        }
    }

    // MARK: Contas e acessos

    private struct Account: Identifiable { var id: String, detail: String, uses: String }
    private var accounts: [Account] {
        Self.accounts(chat).map { Account(id: $0.name, detail: $0.login ?? (en ? "AI" : "IA"), uses: $0.login == nil ? (en ? "the whole team" : "a equipe toda") : "Ada") }
    }
    /// `login` só na conta do GitHub, que é da Ada; as IAs são da equipe toda.
    static func accounts(_ chat: LocalChatViewModel) -> [(name: String, login: String?)] {
        var seen = Set<ProviderID>()
        var list: [(name: String, login: String?)] = chat.engineModels.map(\.provider).filter { seen.insert($0).inserted }.map { (TurnRunner.providerName($0), nil) }
        if chat.github.status.connected { list.append(("GitHub", chat.github.status.login ?? "")) }
        return list
    }
    private var linked: some View {
        PageCard(title: en ? "Linked accounts" : "Contas ligadas", spacing: 4) { Button(en ? "Manage" : "Gerenciar") { go(.settings) }.buttonStyle(.plain) } content: {
            if accounts.isEmpty { QuietNote(en ? "Connect an AI in Settings and it shows up here." : "Ligue uma IA em Ajustes e ela aparece aqui.") }
            ForEach(Array(accounts.enumerated()), id: \.element.id) { at, account in
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(verbatim: account.id).font(.system(size: 14)); Text(verbatim: account.detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                    Spacer(minLength: 6)
                    Text(verbatim: account.uses).foregroundStyle(CompanionStyle.muted)
                }.pageLine(first: at == 0).accessibilityElement(children: .combine)
            }
        }.task { await chat.loadEngineModels() }
    }

    private var latest: some View {
        PageCard(title: en ? "Latest accesses" : "Últimos acessos", spacing: 4) { if !log.entries.isEmpty { Button(en ? "Clear" : "Limpar") { log.clear() }.buttonStyle(.plain) } } content: {
            if log.entries.isEmpty { QuietNote(en ? "Every file, command, event or screen the team touches shows up here, with who allowed it." : "Cada arquivo, comando, evento ou tela em que a equipe mexer aparece aqui, com quem permitiu.") }
            ForEach(Array(log.entries.prefix(8).enumerated()), id: \.element.id) { at, entry in
                HStack(spacing: 10) {
                    if let person = LocalChatPersona(rawValue: entry.agent) { AgentRingAvatar(persona: person, size: 24) } else { Image(systemName: "person.crop.circle").font(.system(size: 18, weight: .light)).frame(width: 24) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name(entry.agent) + ": " + entry.summary.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                        Text(verbatim: entry.answer == .person ? (en ? "you allowed it" : "você permitiu") : entry.answer == .denied ? (en ? "not allowed" : "não foi permitido") : (en ? "already allowed by you" : "já liberado por você"))
                            .font(.system(size: 12)).foregroundStyle(entry.answer == .denied ? .orange : CompanionStyle.muted)
                    }
                    Spacer(minLength: 4)
                    Text(verbatim: ProjectsPage.when(entry.date, en)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                }.pageLine(first: at == 0).help(entry.summary).accessibilityElement(children: .combine)
            }
        }
    }
    private func name(_ id: String) -> String { LocalChatPersona(rawValue: id)?.title ?? projects.book.projects.lazy.flatMap(\.bots).first { $0.id == id }?.name ?? "Bot" }
}

private struct VaultPasswordForm: View {
    let en: Bool
    let save: (String, String, String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var user = ""
    @State private var secret = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(en ? "Keep a password" : "Guardar uma senha").font(.system(size: 20, weight: .light))
            TextField("", text: $title, prompt: hint(en ? "Where it is used" : "De onde é")).accessibilityLabel(en ? "Name" : "Nome")
            TextField("", text: $user, prompt: hint(en ? "User or email" : "Usuário ou e-mail")).accessibilityLabel(en ? "User" : "Usuário")
            SecureField("", text: $secret, prompt: hint(en ? "Password" : "Senha")).accessibilityLabel(en ? "Password" : "Senha").textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 10)
                .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            HStack(spacing: 8) {
                Spacer()
                Button(en ? "Cancel" : "Cancelar") { dismiss() }.buttonStyle(IslandActionStyle(height: 34)).keyboardShortcut(.cancelAction)
                Button(en ? "Keep" : "Guardar") { if save(title, user, secret) { dismiss() } }.buttonStyle(IslandActionStyle(primary: true, height: 34)).keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || secret.isEmpty)
            }.fixedSize(horizontal: false, vertical: true)
        }.textFieldStyle(BoardFieldStyle()).padding(24).frame(width: 400).background(CompanionStyle.background)
    }
}
