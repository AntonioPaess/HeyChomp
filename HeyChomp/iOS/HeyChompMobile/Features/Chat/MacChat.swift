import SwiftUI

/// Como cada modelo aparece no iPhone. A lista é a que o Mac mandou, inteira.
enum MacModels {
    static func groups(_ choices: [CloudOffer.Choice]) -> [(provider: String, name: String, choices: [CloudOffer.Choice])] {
        let order = ["claudeCode", "codex", "antigravity"], found = Dictionary(grouping: choices) { $0.ref.provider }
        func rank(_ provider: String) -> Int { order.firstIndex(of: provider) ?? (provider.hasPrefix("apple") ? 99 : 50) }
        return found.keys.sorted { (rank($0), $0) < (rank($1), $1) }.map { provider in
            let list = found[provider] ?? []
            return (provider, list.first.map { parts($0.title).name } ?? provider, list)
        }
    }
    private static func parts(_ title: String) -> (name: String, model: String?) {
        guard let cut = title.range(of: " · ") else { return (title, nil) }
        return (String(title[..<cut.lowerBound]), String(title[cut.upperBound...]))
    }
    /// "opus", ou "Padrão" quando quem escolhe é o próprio programa.
    static func row(_ choice: CloudOffer.Choice) -> String { parts(choice.title).model ?? tr("Padrão", "Default") }
    static func title(_ ref: BotModelRef, _ offer: CloudOffer?) -> String { offer?.models.first { $0.ref == ref }?.title ?? ref.model }
}

/// O botão pequeno embaixo da mensagem: onde a conversa responde e com qual modelo.
struct ModelChip: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @State private var isChoosing = false

    var body: some View {
        Button { isChoosing = true } label: {
            HStack(spacing: 5) {
                Image(systemName: app.runsOnMac(kind) ? "laptopcomputer" : "iphone").font(.caption)
                Text(label).font(.footnote).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .foregroundStyle(Palette.muted).padding(.horizontal, 10).frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.hapticPlain).disabled(app.macWork[kind] != nil)
        .accessibilityLabel(tr("Modelo: \(label)", "Model: \(label)"))
        .sheet(isPresented: $isChoosing) { ModelSheet(kind: kind).buttonStyle(.haptic) }
    }

    private var label: String {
        guard app.runsOnMac(kind) else { return tr("Neste iPhone", "On this iPhone") }
        if let model = app.conversation(kind).model { return MacModels.title(model, app.cloud.offer) }
        if case .bot(let id) = kind, let model = app.bot(id)?.model { return MacModels.title(model, app.cloud.offer) }
        return tr("Automático", "Automatic")
    }
}

struct ModelSheet: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var isGroup: Bool { switch kind { case .project, .team: true; default: false } }

    var body: some View {
        let runsOnMac = app.runsOnMac(kind), chosen = app.conversation(kind).model, offer = app.cloud.offer
        NavigationStack {
            List {
                Section(tr("No seu Mac", "On your Mac")) {
                    row(kind == .team ? tr("Automático", "Automatic") : isGroup ? tr("O modelo de cada bot", "Each bot's own model") : own, isGroup || kind.agent != nil ? nil : tr("o que está na ficha dele", "the one set for it"), runsOnMac && chosen == nil) { app.choose(kind, here: false, model: nil) }
                }
                ForEach(MacModels.groups(offer?.models ?? []), id: \.provider) { group in
                    Section(group.name) {
                        ForEach(group.choices) { choice in
                            row(MacModels.row(choice), nil, runsOnMac && chosen == choice.ref) { app.choose(kind, here: false, model: choice.ref) }
                        }
                    }
                }
                Section {
                    row(tr("Modelo da Apple", "Apple's model"), app.canAnswerHere(kind) ? tr("funciona sem o Mac; não pesquisa na internet", "works without the Mac; can't search the web") : tr("funciona sem o Mac; só conversa", "works without the Mac; only talks"), !runsOnMac) { app.choose(kind, here: true, model: nil) }
                } header: { Text(tr("Neste iPhone", "On this iPhone")) } footer: {
                    if app.canAnswerHere(kind) { Text(tr("Com um modelo do Mac escolhido, agenda, lembretes e finanças vão para ele. Saúde é sempre respondida no iPhone, porque esses dados nunca passam pelo iCloud.", "With a Mac model chosen, calendar, reminders and finances go to it. Health is always answered on this iPhone, because that data never goes through iCloud.")) }
                }
            }
            .scrollContentBackground(.hidden).background(Palette.sheet)
            .navigationTitle(tr("Quem responde", "Who answers")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Fechar", "Close")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(Palette.sheet)
    }

    private var own: String {
        if case .bot(let id) = kind, let model = app.bot(id)?.model { return MacModels.title(model, app.cloud.offer) }
        return tr("Automático", "Automatic")
    }

    private func row(_ title: String, _ detail: String?, _ isOn: Bool, _ pick: @escaping () -> Void) -> some View {
        Button { pick(); dismiss() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(Palette.ink)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.muted) }
                }
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.hapticPlain).listRowBackground(Palette.raised).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// O que o Mac está fazendo com o pedido desta conversa.
struct MacWorkRow: View {
    let kind: Conversation.Kind
    let work: MacWork
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(work.permits) { MacPermitCard(permit: $0, kind: kind) }
            if work.permits.isEmpty {
                ChompWait(plays: face.agent == .chomp && working != nil, since: work.ask.date, word: working ?? "") { TimelineView(.periodic(from: work.ask.date, by: 1)) { context in
                    HStack(spacing: 10) {
                        if let step = working { SpeakerScene(kind: face); WorkPhraseText(step: step, since: work.ask.date, prefix: app.title(of: face) + " · ", showsTime: true).font(.footnote) }
                        else {
                            SpeakerFace(kind: face, size: 30)
                            ProgressView().controlSize(.small)
                            Text(status(context.date)).font(.footnote).foregroundStyle(Palette.muted).contentTransition(.opacity)
                        }
                    }
                } }
                .accessibilityElement(children: .combine)
                if work.reply == nil, app.canAnswerHere(kind) {
                    TimelineView(.periodic(from: work.ask.date, by: 5)) { context in
                        if context.date.timeIntervalSince(work.ask.date) >= 15 {
                            Button(tr("Responder neste iPhone", "Answer on this iPhone")) { app.answerHere(kind) }
                                .font(.footnote.weight(.medium)).foregroundStyle(Palette.accent).frame(minHeight: 44).buttonStyle(.hapticPlain).disabled(app.thinking != nil)
                        }
                    }
                }
            }
        }
    }

    private var face: Conversation.Kind { work.reply?.bot.flatMap(UUID.init(uuidString:)).flatMap { app.bot($0) == nil ? nil : .bot($0) } ?? kind }

    /// O passo do Mac, quando ele já está trabalhando e nada impede a conversa.
    private var working: String? {
        guard app.desk.problem == nil, let reply = work.reply, reply.state != .queued else { return nil }
        return reply.step ?? tr("pensando", "thinking")
    }

    private func status(_ now: Date) -> String {
        if app.desk.problem == .offline { return tr("Sem internet. O pedido vai assim que voltar.", "No internet. The request goes as soon as it's back.") }
        if app.desk.problem == .full { return tr("Seu iCloud está cheio, e o pedido não saiu daqui. Libere espaço ou use o modelo deste iPhone.", "Your iCloud is full, and the request didn't leave. Free up space or use this iPhone's model.") }
        if app.desk.problem == .noAccount { return tr("Entre no iCloud nos Ajustes do iPhone para falar com o Mac.", "Sign in to iCloud in iPhone Settings to reach your Mac.") }
        guard let reply = work.reply, reply.state == .queued else {
            return now.timeIntervalSince(work.ask.date) < 20 ? tr("Chamando o Mac", "Calling your Mac") : tr("Esperando o Mac. Ele precisa estar ligado, com o HeyChomp aberto.", "Waiting for your Mac. It must be on, with HeyChomp open.")
        }
        return tr("Na fila do \(reply.name)", "In line on \(reply.name)")
    }
}

/// Na espera do Chomp, de vez em quando, uma cena pequena no lugar da frase.
struct ChompWait<Line: View>: View {
    let plays: Bool, since: Date, word: String
    @ViewBuilder let line: () -> Line
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        if plays {
            WaitSkitLine(since: since, word: word, ink: .phone, calm: calm, line: line) { Image(decorative: Agent.chomp.figure).resizable().scaledToFit() } elinor: { Image(decorative: Agent.elinor.figure).resizable().scaledToFit() }
        } else { line() }
    }
}

/// O que o Mac faz nesta conversa por um pedido feito lá.
struct MacNowRow: View {
    let kind: Conversation.Kind
    @Environment(AppModel.self) private var app

    var body: some View {
        let needs = app.macNeeds(kind)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(needs) { MacPermitCard(permit: $0.permit, kind: kind, isSealed: $0.sealed == true) }
            if needs.isEmpty, let work = app.macWork(at: kind) {
                ChompWait(plays: work.who == Agent.chomp.rawValue, since: work.since, word: work.step ?? tr("pensando", "thinking")) { HStack(spacing: 10) {
                    if let kind = app.kind(who: work.who) { SpeakerScene(kind: kind) } else { WhoFace(who: work.who, size: 30) }
                    WorkPhraseText(step: work.step ?? tr("trabalhando no Mac", "working on the Mac"), since: work.since, prefix: work.name + " · ", showsTime: true).font(.footnote)
                } }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Uma permissão pedida no Mac. Vale a mesma regra de lá: texto longo só se permite depois de lido.
struct MacPermitCard: View {
    let permit: CloudReply.Permit
    let kind: Conversation.Kind
    var isSealed = false
    @Environment(AppModel.self) private var app
    @State private var hasRead = false
    @State private var textHeight: CGFloat = 200
    @State private var reply = PermitReply()
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let scene = permit.scene { PermitStage(scene: scene, reply: reply, ink: .phone, calm: calm) { SceneActor(kind: speaker) } }
            VStack(alignment: .leading, spacing: 3) {
                Text(permit.title).font(.body)
                Text(tr("\(permit.place) · no Mac", "\(permit.place) · on the Mac")).font(.footnote).foregroundStyle(Palette.muted)
            }
            if let reason = permit.reason { Text(reason).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            if let detail = permit.detail {
                ScrollView {
                    Text(detail).font(.footnote.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                .frame(height: min(200, textHeight)).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.raised))
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, now in textHeight = now }
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY >= $0.contentSize.height - 8 } action: { _, atEnd in if atEnd { hasRead = true } }
                if !hasRead { Text(tr("Role até o fim para poder permitir.", "Scroll to the end to be able to allow it.")).font(.footnote).foregroundStyle(Palette.muted) }
            } else if !permit.summary.isEmpty {
                Text(permit.summary).font(.subheadline.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.raised))
            }
            if isSealed { Text(AppModel.sealedText).font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
            else if reply.isAnswered { PermitAnswer(allowed: reply.allowed) } else {
                HStack(spacing: 8) {
                    Button(tr("Permitir uma vez", "Allow once")) { answer(true) }.buttonStyle(.chompPrimary).disabled(permit.detail != nil && !hasRead)
                    Button(tr("Negar", "Deny")) { answer(false) }.buttonStyle(.chompSecondary)
                }
            }
        }
        .card(padding: 14)
        .onDisappear { reply.deliver() }
    }
    private func answer(_ allow: Bool) { reply.answer(allow, calm: calm || permit.scene == nil) { app.answerPermit(permit.id, allow: allow) } }
    private var speaker: Conversation.Kind {
        if let bot = permit.bot.flatMap(UUID.init) { return .bot(bot) }
        return permit.agent.flatMap(Agent.init).map { .agent($0) } ?? kind
    }
}

/// O texto se escreve na tela, com a ponta aparecendo aos poucos. A resposta já chegou inteira.
struct WrittenReply<Content: View>: View {
    let text: String
    let isFresh: Bool
    let finished: () -> Void
    @ViewBuilder let content: (String, _ tail: Int) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int?

    static var tail: Int { 14 }
    /// Curta escreve devagar; longa acelera, para nunca passar de uns quatro segundos.
    static func seconds(_ count: Int) -> Double { min(4.2, max(0.5, Double(count) / 190)) }

    var body: some View {
        let count = isFresh && !reduceMotion ? shown ?? 0 : text.count
        // A pilha existe mesmo com o texto ainda vazio; sem ela a animação não teria onde começar.
        VStack(alignment: .leading, spacing: 10) { content(count >= text.count ? text : String(text.prefix(count)), count >= text.count ? 0 : Self.tail) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: isFresh) {
                guard isFresh else { return }
                guard !reduceMotion else { return finished() }
                let start = Date.now, total = text.count, length = Self.seconds(total)
                while !Task.isCancelled {
                    let part = min(1, Date.now.timeIntervalSince(start) / length)
                    shown = Int(Double(total) * (1 - pow(1 - part, 1.6)))
                    if part >= 1 { break }
                    try? await Task.sleep(for: .milliseconds(33))
                }
                finished()
            }
            .accessibilityElement(children: isFresh ? .ignore : .contain).accessibilityLabel(isFresh ? text : "")
    }

    /// As últimas letras mais claras, como tinta secando.
    static func fading(_ text: AttributedString, _ tail: Int) -> AttributedString {
        guard tail > 0 else { return text }
        var text = text, end = text.endIndex
        for step in 0..<tail {
            guard end > text.startIndex else { break }
            let start = text.index(beforeCharacter: end)
            text[start..<end].foregroundColor = Palette.ink.opacity(Double(step + 1) / Double(tail + 1))
            end = start
        }
        return text
    }
}
