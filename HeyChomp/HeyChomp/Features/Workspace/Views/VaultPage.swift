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
            Image(systemName: item.kind == .password ? "key" : "doc").font(.system(size: 14)).frame(width: 34, height: 34).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        if panel.runModal() == .OK, let url = panel.url { _ = vault.export(item, to: url) }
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

    enum Reach: Equatable { case yes, asks, no }
    struct Rule: Identifiable { var id: String; var name: String; var reach: [LocalChatPersona: Reach] }
    /// Só o que o app faz hoje. Uma linha sem ninguém também é resposta.
    static func rules(healthAllowed: Bool, calendarAllowed: Bool, github: Bool, en: Bool) -> [Rule] {
        [Rule(id: "vault", name: en ? "Passwords and documents" : "Senhas e documentos", reach: [:]),
         Rule(id: "money", name: en ? "Finances" : "Finanças", reach: [.elinor: .yes]),
         Rule(id: "health", name: en ? "Health" : "Saúde", reach: healthAllowed ? [.rita: .yes] : [:]),
         Rule(id: "calendar", name: en ? "Calendar" : "Agenda", reach: calendarAllowed ? [.gantt: .yes] : [:]),
         Rule(id: "github", name: "GitHub", reach: github ? [.ada: .yes] : [:]),
         Rule(id: "screen", name: en ? "Screen" : "Tela", reach: Dictionary(uniqueKeysWithValues: [LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni].map { ($0, .asks) }))]
    }

    private var reach: some View {
        let people: [LocalChatPersona] = [.sig, .rita, .ada, .gantt, .elinor, .toni]
        return PageCard(title: en ? "Who reaches what" : "Quem alcança o quê", spacing: 4) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ForEach(people, id: \.self) { AgentRingAvatar(persona: $0, size: 26).frame(width: 42).help($0.title) }
            }
            ForEach(Self.rules(healthAllowed: health.snapshot != nil && health.teamUses, calendarAllowed: calendar.accessState == .fullAccess, github: chat.github.status.connected, en: en)) { rule in
                HStack(spacing: 0) {
                    Text(verbatim: rule.name).lineLimit(1)
                    Spacer(minLength: 4)
                    ForEach(people, id: \.self) { person in
                        let reach = rule.reach[person] ?? .no
                        Text(verbatim: reach == .yes ? (en ? "yes" : "sim") : reach == .asks ? (en ? "asks" : "pede") : "·").font(.system(size: 12))
                            .foregroundStyle(reach == .yes ? CompanionStyle.accent : reach == .asks ? CompanionStyle.ink : CompanionStyle.muted.opacity(0.5)).frame(width: 42)
                            .accessibilityLabel(person.title + ": " + (reach == .yes ? (en ? "yes" : "sim") : reach == .asks ? (en ? "asks" : "pede") : (en ? "no" : "não")))
                    }
                }.pageLine()
            }
            QuietNote(en ? "Spending always asks. Sending, deleting and publishing ask until you allow them for good." : "Gastar sempre pergunta. Enviar, apagar e publicar perguntam até você liberar de vez.").font(.system(size: 12))
        }
    }

    // MARK: Contas e acessos

    private struct Account: Identifiable { var id: String, detail: String, uses: String }
    private var accounts: [Account] {
        var seen = Set<ProviderID>()
        let models = chat.engineModels.map(\.provider).filter { seen.insert($0).inserted }
        var list = models.map { Account(id: TurnRunner.providerName($0), detail: en ? "AI" : "IA", uses: en ? "the whole team" : "a equipe toda") }
        if chat.github.status.connected { list.append(Account(id: "GitHub", detail: chat.github.status.login ?? "", uses: "Ada")) }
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
        }.textFieldStyle(BoardFieldStyle()).padding(24).frame(width: 400).background(Color.black)
    }
}
