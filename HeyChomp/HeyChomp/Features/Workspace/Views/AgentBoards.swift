import SwiftUI

// As páginas da Ada e do Toni, só com o que o Mac sabe de verdade.

/// Um trabalho feito: quem fez, o pedido, quando e quanto custou.
struct RunLine: View {
    let run: BotRun
    let who: LocalChatPersona
    let en: Bool
    var first = false
    var body: some View {
        let cost = run.uses.compactMap(\.brl).reduce(0, +)
        HStack(spacing: 10) {
            AgentRingAvatar(persona: who, size: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: run.request.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                Text(verbatim: [run.failed ? (en ? "did not finish" : "não terminou") : nil, run.uses.first.map { ModelName.title($0.ref) }, cost > 0 ? UsageText.money(cost) : nil].compactMap(\.self).joined(separator: " · "))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(verbatim: ProjectsPage.when(run.date, en)).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
        }.pageLine(first: first).help(run.answer).accessibilityElement(children: .combine)
    }
}

/// Barra fina de cota ou de meta.
struct ThinBar: View {
    let part: Double
    var tint = CompanionStyle.accent
    var body: some View {
        GeometryReader { area in
            Capsule().fill(CompanionStyle.edge.opacity(0.1)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: area.size.width * min(1, max(0, part))) }
        }.frame(height: 5).accessibilityHidden(true)
    }
}

/// Texto calmo no lugar de uma lista vazia.
struct QuietNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(verbatim: text).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }
}

/// Ada: o que está rodando, quanto as IAs gastaram, os pull requests e os projetos.
struct AdaBoard: View {
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var projects = ProjectsViewModel.shared
    let en: Bool
    let locale: Locale
    let go: (AppSection) -> Void
    let open: (String) -> Void
    /// Manda o pedido para a Ada numa conversa nova e abre a conversa.
    let ask: (String) -> Void
    @State private var panel: PullPanel.Opened?
    @EnvironmentObject private var aiUsage: AIUsageViewModel
    @EnvironmentObject private var codex: CodexUsageViewModel
    @State private var usage: MacUsage?

    private struct Going: Identifiable { var id: String, title: String, detail: String, value: String }
    private func going(_ now: Date) -> [Going] {
        var list: [Going] = projects.doing[LocalChatPersona.ada.rawValue].map { [Going(id: "ada", title: $0, detail: "Ada", value: en ? "now" : "agora")] } ?? []
        for project in projects.book.projects { for bot in project.bots { if let request = projects.doing[bot.id] { list.append(Going(id: bot.id, title: request, detail: bot.name + " · " + project.name, value: en ? "now" : "agora")) } } }
        for work in aiUsage.analytics.work.filter({ $0.isCurrent(at: now) }).sorted(by: { $0.lastSeen > $1.lastSeen }) {
            list.append(Going(id: "s" + work.id, title: work.project, detail: work.provider.title + " · " + work.model, value: work.elapsed(at: now)))
        }
        return list
    }

    var body: some View {
        let github = chat.github.status, asked = github.snapshot?.reviewRequested ?? []
        let mine = (github.snapshot?.myPRs ?? []).filter { pull in !asked.contains { $0.url == pull.url } }
        let pane = usage?.pane(days: 7, provider: nil), done = projects.team.filter { $0.bot == LocalChatPersona.ada.rawValue && !["", "—"].contains($0.request.trimmingCharacters(in: .whitespacesAndNewlines)) }
        VStack(spacing: PageGrid.gap) {
            TimelineView(.periodic(from: .now, by: 30)) { moment in inProgress(going(moment.date), last: done.first) }.fixedSize(horizontal: false, vertical: true).cascade(0)
            PageRow(height: 132) {
                DayFigure(title: en ? "AI spending · 7 days" : "Gasto de IA · 7 dias", value: pane?.cost ?? "–", detail: en ? "estimated · open AI usage" : "estimado · abrir Uso de IA", action: { go(.aiLimits) }) { MiniBars(values: (pane?.bars ?? []).map { Int(clamping: $0 / 1000) }) }
                DayFigure(title: en ? "Tokens · 7 days" : "Tokens · 7 dias", value: pane.map { compact($0.tokens) } ?? "–", detail: en ? "all AIs on this Mac" : "todas as IAs deste Mac", action: { go(.aiLimits) }) { EmptyView() }
                DayFigure(title: en ? "Open PRs" : "PRs abertos", value: github.snapshot == nil ? "–" : "\(asked.count + mine.count)",
                          detail: !github.connected ? (en ? "connect GitHub below" : "conecte o GitHub abaixo") : github.snapshot == nil ? (en ? "reading GitHub" : "lendo o GitHub") : asked.isEmpty ? (en ? "none waiting for you" : "nenhum esperando você") : en ? "\(asked.count) waiting for you" : "\(asked.count) esperando você",
                          action: { if github.connected { panel = PullPanel.Opened(url: nil) } }) { EmptyView() }
            }.cascade(1)
            PageRow { providers; projectList }.cascade(2)
            PageRow {
                PageCard(title: en ? "Pull requests" : "Pull requests", spacing: 4) {
                    if !github.connected { QuietNote(en ? "With GitHub connected, open pull requests and the ones waiting for your review show up here." : "Com o GitHub conectado, os PRs abertos e os que esperam sua revisão aparecem aqui.") }
                    else if asked.isEmpty && mine.isEmpty { QuietNote(en ? "No open pull requests." : "Nenhum PR aberto.") }
                    ForEach(asked.prefix(5), id: \.url) { pull($0, asks: true) }
                    ForEach(mine.prefix(max(0, 5 - asked.count)), id: \.url) { pull($0, asks: false) }
                }
                PageCard(title: en ? "What Ada did" : "O que a Ada fez", spacing: 4) {
                    if done.isEmpty { QuietNote(en ? "Show her some code and it starts here." : "Mostre um código a ela e começa por aqui.") }
                    ForEach(done.prefix(5)) { run in
                        Button { if let talk = chat.conversations.first(where: { $0.persona == .ada }) { open(talk.id) } } label: { RunLine(run: run, who: .ada, en: en).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }
                }
            }.cascade(3)
            AdaGitHubCard(model: chat.github, en: en).cascade(4)
        }
        .task(id: aiUsage.analytics.points.count) { usage = .now(projects: projects, ai: aiUsage, codex: codex) }
        .sheet(item: $panel) { opened in
            PullPanel(pulls: asked.map { ($0, true) } + mine.map { ($0, false) }, opened: opened.url, busy: chat.generatingID != nil, en: en, locale: locale) { ask($0) }
        }
    }

    private func inProgress(_ list: [Going], last: BotRun?) -> some View {
        PageCard(title: en ? "In progress" : "Em andamento", spacing: 4) { Text(verbatim: list.isEmpty ? "" : "\(list.count)").monospacedDigit() } content: {
            if list.isEmpty { QuietNote(last.map { (en ? "Nothing running. Last: " : "Nada rodando. Por último: ") + $0.request.replacingOccurrences(of: "\n", with: " ") } ?? (en ? "Nothing running right now." : "Nada rodando agora.")).lineLimit(1) }
            ForEach(Array(list.prefix(5).enumerated()), id: \.element.id) { at, item in
                HStack(spacing: 12) {
                    Circle().fill(CompanionStyle.accent).frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.title.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 14)).lineLimit(1)
                        Text(verbatim: item.detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: item.value).font(.system(size: 13)).monospacedDigit().foregroundStyle(CompanionStyle.accent)
                }.pageLine(first: at == 0).accessibilityElement(children: .combine)
            }
        }
    }

    /// A parte de cada IA na semana e quanto da cota já foi.
    private var providers: some View {
        let shares = (usage?.pane(days: 7, provider: nil)?.shares ?? []).filter { $0.tokens > 0 }, total = max(1, shares.reduce(Int64(0)) { $0 + $1.tokens }), limits = usage?.limits ?? []
        let names = shares.map(\.name) + Set(limits.map(\.provider)).subtracting(shares.map(\.name)).sorted()
        return PageCard(title: en ? "By AI" : "Por IA") { Text(en ? "7 days" : "7 dias") } content: {
            if names.isEmpty { QuietNote(en ? "No AI used this week." : "Nenhuma IA usada nesta semana.") }
            ForEach(names, id: \.self) { name in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: name).font(.system(size: 14))
                        Spacer(minLength: 6)
                        if let share = shares.first(where: { $0.name == name }) { Text(verbatim: "\(Int((Double(share.tokens) / Double(total) * 100).rounded()))%").monospacedDigit() }
                    }
                    ForEach(limits.filter { $0.provider == name }) { limit in
                        ThinBar(part: limit.used, tint: limit.used >= 0.8 ? .orange : CompanionStyle.accent)
                        Text(verbatim: [(en ? "quota" : "cota") + limit.title.dropFirst(name.count) + ": \(Int((limit.used * 100).rounded()))%", limit.resetsAt.flatMap { $0 > .now ? (en ? "renews " : "renova ") + $0.formatted(.relative(presentation: .named).locale(locale)) : nil }].compactMap(\.self).joined(separator: ", "))
                            .font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                    }
                }.accessibilityElement(children: .combine)
            }
        }
    }

    private var projectList: some View {
        PageCard(title: en ? "Projects" : "Projetos", spacing: 4) { Button(en ? "See all" : "Ver todos") { go(.projects) }.buttonStyle(.plain) } content: {
            let all = projects.book.projects
            if all.isEmpty { QuietNote(en ? "Create a project and its bots show up here." : "Crie um projeto e os bots dele aparecem aqui.") }
            ForEach(Array(all.prefix(6).enumerated()), id: \.element.id) { at, project in
                let busy = project.bots.filter { projects.doing[$0.id] != nil }.count
                Button { projects.selected = project.id; go(.projects) } label: {
                    HStack {
                        Text(verbatim: project.name).font(.system(size: 14)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(verbatim: busy > 0 ? (en ? "\(busy) working" : busy == 1 ? "1 bot trabalhando" : "\(busy) bots trabalhando") : en ? "\(project.bots.count) bots, free" : project.bots.count == 1 ? "1 bot, livre" : "\(project.bots.count) bots, livres")
                            .foregroundStyle(busy > 0 ? CompanionStyle.accent : CompanionStyle.muted)
                    }.pageLine(first: at == 0).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }

    private func pull(_ item: AdaGitHubPullRequest, asks: Bool) -> some View {
        Button { panel = PullPanel.Opened(url: item.url) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "#\(item.number) " + item.title).lineLimit(1)
                    Text(verbatim: item.repository + (item.draft ? (en ? " · draft" : " · rascunho") : "")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 6)
                if asks { Text(en ? "your review" : "sua revisão").foregroundStyle(CompanionStyle.accent) }
            }.pageLine().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func compact(_ value: Int64) -> String { Double(value).formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(locale)) }
}

/// Toni: o que ele está fazendo, o que achou, e pedidos prontos. Ele prepara; quem paga, liga ou envia é a pessoa.
struct ToniBoard: View {
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var projects = ProjectsViewModel.shared
    let en: Bool
    /// Manda o pedido para o Toni numa conversa nova e abre a conversa.
    let ask: (String) -> Void
    let open: (String) -> Void
    @State private var place = ""
    @State private var message = ""
    @State private var phone = ""
    @State private var found: [ReplyProduct] = []
    @Environment(\.openURL) private var openURL

    @State var asking: ToniAsk?
    @State private var first = ""
    @State private var second = ""
    @FocusState private var typing: Bool
    private static let ideas: [ToniAsk] = [.product, .place, .trip, .message]
    private var talks: [LocalChatConversation] { chat.conversations.filter { $0.persona == .toni }.sorted { $0.updatedAt > $1.updatedAt } }

    var body: some View {
        let done = projects.team.filter { $0.bot == LocalChatPersona.toni.rawValue && !["", "—"].contains($0.request.trimmingCharacters(in: .whitespacesAndNewlines)) }, doing = projects.doing[LocalChatPersona.toni.rawValue]
        VStack(spacing: PageGrid.gap) {
            PageRow {
                PageCard(title: en ? "Leave it to me" : "Deixa comigo", spacing: 4) {
                    ForEach(Array(Self.ideas.enumerated()), id: \.element.id) { at, idea in
                        VStack(alignment: .leading, spacing: 10) {
                            Button { withAnimation(.snappy(duration: 0.25)) { asking = asking == idea ? nil : idea }; first = ""; second = ""; typing = asking != nil } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: idea.icon).font(.system(size: 14)).frame(width: 34, height: 34).background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) { Text(verbatim: idea.title(en)).font(.system(size: 14)); Text(verbatim: idea.detail(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(CompanionStyle.muted).rotationEffect(.degrees(asking == idea ? 90 : 0))
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(asking == idea ? .isSelected : [])
                            if asking == idea { form(idea).transition(.opacity) }
                        }.pageLine(first: at == 0)
                            // As linhas dividem a altura por igual; a aberta precisa da dela inteira.
                            .fixedSize(horizontal: false, vertical: asking == idea)
                    }
                }
                PageCard(title: doing == nil ? (en ? "Latest requests" : "Últimos pedidos") : en ? "In progress" : "Em andamento", spacing: 4) {
                    if let doing {
                        HStack(spacing: 10) {
                            AgentRingAvatar(persona: .toni, size: 24)
                            Text(verbatim: doing.replacingOccurrences(of: "\n", with: " ")).lineLimit(2)
                            Spacer(minLength: 4)
                            Text(en ? "now" : "agora").foregroundStyle(CompanionStyle.accent)
                        }.pageLine(first: true)
                    }
                    if doing == nil, done.isEmpty { QuietNote(en ? "What you ask Toni shows up here, with the time and the cost." : "O que você pedir ao Toni aparece aqui, com a hora e o custo.") }
                    ForEach(Array(done.prefix(doing == nil ? 4 : 3).enumerated()), id: \.element.id) { at, run in
                        Button { if let talk = talks.first { open(talk.id) } } label: { RunLine(run: run, who: .toni, en: en, first: doing == nil && at == 0).contentShape(Rectangle()) }.buttonStyle(.plain)
                            .fixedSize(horizontal: false, vertical: asking != nil || done.count < 3)
                    }
                }
            }.cascade(0)
            if !found.isEmpty {
                PageCard(title: en ? "What Toni found" : "O que o Toni achou") { Text(en ? "you choose and buy in the store" : "você escolhe e compra na loja") } content: {
                    ReplyProductsView(products: found, en: en, size: 13, ink: CompanionStyle.ink, muted: CompanionStyle.muted, line: CompanionStyle.separator, fill: CompanionStyle.edge.opacity(0.05))
                }.cascade(1)
            }
            PageRow {
                PageCard(title: en ? "Open in Maps" : "Abrir no Mapas") {
                    QuietNote(en ? "Restaurant, store or address, in Maps." : "Restaurante, loja ou endereço, no Mapas.")
                    TextField("", text: $place, prompt: hint(en ? "Italian near me" : "Italiano perto de mim")).accessibilityLabel(en ? "Place" : "Lugar").onSubmit { go(AssistantLinks.place(place)) }
                    Button(en ? "Search in Maps" : "Procurar no Mapas") { go(AssistantLinks.place(place)) }.buttonStyle(FinanceButton(primary: true)).disabled(AssistantLinks.place(place) == nil)
                }
                PageCard(title: en ? "WhatsApp and phone" : "WhatsApp e telefone") {
                    QuietNote(en ? "WhatsApp opens with the text ready. You press send." : "O WhatsApp abre com o texto pronto. Quem envia é você.")
                    TextField("", text: $phone, prompt: hint(en ? "Number with country code (optional)" : "Número com DDI e DDD (opcional)")).accessibilityLabel(en ? "Number" : "Número")
                    TextField("", text: $message, prompt: hint(en ? "Message" : "Mensagem"), axis: .vertical).accessibilityLabel(en ? "Message" : "Mensagem").lineLimit(2...5)
                    HStack(spacing: 8) {
                        Button(en ? "Open WhatsApp" : "Abrir o WhatsApp") { go(AssistantLinks.whatsApp(message, phone: phone)) }.buttonStyle(FinanceButton(primary: true)).disabled(AssistantLinks.whatsApp(message, phone: phone) == nil)
                        Button(en ? "Call" : "Ligar") { go(AssistantLinks.call(phone)) }.buttonStyle(FinanceButton()).disabled(AssistantLinks.call(phone) == nil)
                    }
                }
            }.textFieldStyle(BoardFieldStyle()).cascade(2)
            Text(en ? "Toni doesn't buy, book or call on his own yet: he prepares it and you finish." : "O Toni ainda não compra, reserva nem liga sozinho: ele prepara e você conclui.")
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: talks.first?.updatedAt) { found = Self.products(talks) }
    }

    private func form(_ idea: ToniAsk) -> some View {
        let words = idea.fields(en), request = idea.request(first, second, en), busy = chat.generatingID != nil
        func go() { if let request, !busy { ask(request); asking = nil } }
        return VStack(alignment: .leading, spacing: 8) {
            TextField("", text: $first, prompt: hint(words[0])).accessibilityLabel(words[0]).focused($typing).onSubmit(go)
            TextField("", text: $second, prompt: hint(words[1])).accessibilityLabel(words[1]).onSubmit(go)
            HStack(spacing: 10) {
                Button(en ? "Ask Toni" : "Pedir ao Toni", action: go).buttonStyle(FinanceButton(primary: true)).disabled(request == nil || busy)
                if busy { QuietNote(en ? "Someone is answering. Wait for them to finish." : "Alguém da equipe está respondendo. Espere terminar.").font(.system(size: 12)) }
            }
        }.textFieldStyle(BoardFieldStyle())
    }

    /// Os produtos da resposta mais recente que tem algum.
    static func products(_ talks: [LocalChatConversation]) -> [ReplyProduct] {
        for talk in talks.prefix(6) {
            for message in talk.messages.reversed().prefix(20) where message.role == .assistant {
                let list = ReplyProduct.find(message.text)
                if !list.isEmpty { return list }
            }
        }
        return []
    }
    private func go(_ url: URL?) { if let url { openURL(url) } }
}

/// Os PRs abertos sem sair do app: o que mudou, como estão os testes e o botão para a Ada revisar.
struct PullPanel: View {
    struct Opened: Identifiable { var url: String?; var id: String { url ?? "todos" } }
    let pulls: [(item: AdaGitHubPullRequest, asksMe: Bool)]
    let busy: Bool
    let en: Bool
    let locale: Locale
    let ask: (String) -> Void
    @State private var opened: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(pulls: [(item: AdaGitHubPullRequest, asksMe: Bool)], opened: String?, busy: Bool, en: Bool, locale: Locale, ask: @escaping (String) -> Void) {
        self.pulls = pulls; self.busy = busy; self.en = en; self.locale = locale; self.ask = ask
        _opened = State(initialValue: opened ?? pulls.first?.item.url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(en ? "Open PRs" : "PRs abertos").font(.system(size: 28, weight: .thin)).accessibilityAddTraits(.isHeader)
                Text(verbatim: "\(pulls.count)").font(.system(size: 14)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
                Spacer(minLength: 8)
                Button(en ? "Close" : "Fechar") { dismiss() }.buttonStyle(IslandActionStyle(height: 34)).fixedSize().keyboardShortcut(.cancelAction)
            }
            if pulls.isEmpty { QuietNote(en ? "No open pull requests." : "Nenhum PR aberto.") }
            ScrollView {
                VStack(spacing: 12) { ForEach(pulls, id: \.item.url) { card($0.item, asksMe: $0.asksMe) } }
            }
            QuietNote(en ? "Ada only reads GitHub. She answers in chat and publishes nothing." : "A Ada só lê o GitHub. Ela responde na conversa e não publica nada.").font(.system(size: 12))
        }
        .padding(24).frame(width: 640, height: min(700, 420 + CGFloat(pulls.count) * 82)).background(CompanionStyle.background)
    }

    private func card(_ item: AdaGitHubPullRequest, asksMe: Bool) -> some View {
        let isOpen = opened == item.url, ci = PullAsk.ci(item.ci, en), failed = item.ci == "failure"
        return VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.snappy(duration: 0.25)) { opened = isOpen ? nil : item.url } } label: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: item.title).font(.system(size: 15)).lineLimit(isOpen ? 3 : 1).multilineTextAlignment(.leading)
                        Text(verbatim: ["\(item.repository) #\(item.number)", item.author, item.updatedAt?.formatted(.relative(presentation: .named).locale(locale))].compactMap(\.self).joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if asksMe { Text(en ? "your review" : "sua revisão").font(.system(size: 12, weight: .medium)).foregroundStyle(CompanionStyle.accent) }
                    else if let ci { Text(verbatim: ci).font(.system(size: 12)).foregroundStyle(failed ? CompanionStyle.negative : CompanionStyle.muted) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 24) {
                        if let files = item.files { fact(en ? "Files" : "Arquivos", "\(files)") }
                        if let added = item.added, let removed = item.removed { fact(en ? "Lines" : "Linhas", "+\(added)  −\(removed)") }
                        fact(en ? "Checks" : "Testes", ci ?? (en ? "none" : "sem testes"), failed ? CompanionStyle.negative : CompanionStyle.ink)
                        fact(en ? "Review" : "Revisão", item.draft ? (en ? "draft" : "rascunho") : PullAsk.review(state: item.review, en) ?? (en ? "not asked" : "não pedida"))
                    }
                    if let branch = item.branch, let base = item.base { Text(verbatim: branch + " → " + base).font(.system(size: 12, design: .monospaced)).foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                    if let about = item.about { Text(verbatim: about).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(8).textSelection(.enabled) }
                    HStack(spacing: 8) {
                        Button(en ? "Ask Ada to review" : "Pedir revisão à Ada") { dismiss(); ask(PullAsk.review(item.repository, item.number, en)) }.buttonStyle(FinanceButton(primary: true)).disabled(busy)
                        Button(en ? "Open on GitHub" : "Abrir no GitHub") { if let url = URL(string: item.url), url.scheme == "https" { openURL(url) } }.buttonStyle(FinanceButton())
                        if busy { QuietNote(en ? "The team is answering something." : "A equipe está respondendo algo.").font(.system(size: 12)) }
                    }
                }.transition(.opacity)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func fact(_ title: String, _ value: String, _ tint: Color = CompanionStyle.ink) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(verbatim: title).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted); Text(verbatim: value).font(.system(size: 14)).monospacedDigit().foregroundStyle(tint).lineLimit(1) }.accessibilityElement(children: .combine)
    }
}
