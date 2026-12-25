import SwiftUI

/// A conversa de um grupo: a equipe fixa ou os bots de um projeto. As falas chegam pelo motor;
/// sem ele, a tela explica quem está no grupo e deixa o envio desligado.
struct GroupConversation: View {
    @ObservedObject var model = ProjectsViewModel.shared
    @ObservedObject var permissions = EnginePermissionCenter.shared
    let group: String
    let en: Bool
    let animates: Bool
    let openProject: () -> Void
    @State private var draft = ""
    @State private var rules = false
    private var members: [ProjectsViewModel.Member] { model.members(of: group) }
    private var isBoard: Bool { group == ProjectBook.board }
    private var name: String { isBoard ? (en ? "The team" : "Diretoria") : model.project(group)?.name ?? "" }
    static func title(_ group: String, model: ProjectsViewModel, en: Bool) -> String { group == ProjectBook.board ? (en ? "The team" : "Diretoria") : model.project(group)?.name ?? "" }

    var body: some View {
        let messages = model.messages(group)
        VStack(spacing: 0) {
            header.padding(.bottom, 12)
            if messages.isEmpty { cast }
            else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(messages) { message($0).id($0.id) }
                            if let author = model.writing[group] { writing(author) }
                        }.padding(.vertical, 14).frame(maxWidth: 760).frame(maxWidth: .infinity)
                    }.scrollIndicators(.hidden)
                        .onChange(of: messages.count, initial: true) { if let last = messages.last { withAnimation(animates ? .easeOut(duration: 0.25) : nil) { reader.scrollTo(last.id, anchor: .bottom) } } }
                }
            }
            if let request = permissions.pending.first(where: { $0.agent.project == group }) {
                EnginePermissionCard(request: request) { choice in
                    permissions.answer(request.idempotencyKey, allow: choice != .deny, always: choice == .always)
                }.id(request.idempotencyKey).frame(maxWidth: 760).padding(.top, 12)
            }
            composer.padding(.top, 12).frame(maxWidth: 760)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: -9) { ForEach(members.prefix(4)) { face($0.author, size: 32) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                Text(verbatim: isBoard ? (en ? "Group · Chomp hands out the work" : "Grupo · o Chomp distribui") : (en ? "Group · " : "Grupo · ") + ProjectsPage.count(members.count, en) + (en ? " and you" : " e você")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(en ? "Members and rules" : "Membros e regras") { rules = true }.buttonStyle(IslandActionStyle()).fixedSize()
                .popover(isPresented: $rules, arrowEdge: .bottom) { rulesCard }
        }.padding(.horizontal, 16).frame(height: 60).dashCard()
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(en ? "Members and rules" : "Membros e regras")
            ForEach(members) { member in
                HStack(spacing: 10) {
                    face(member.author, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: member.name).font(.system(size: 13))
                        Text(verbatim: role(member.author)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    if case .bot(let id) = member.author, let bot = model.project(group)?.bots.first(where: { $0.id == id }) { Text(verbatim: bot.access.name(en)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                }
            }
            Text(isBoard ? (en ? "Without a name, Chomp decides who answers. With @, only the one you called." : "Sem nome, o Chomp decide quem responde. Com @, responde só quem você chamou.")
                         : (en ? "With @, the bot you called answers. Without it, whoever spoke last. The files stay in the project's folder." : "Com @, responde o bot que você chamou. Sem @, quem falou por último. Os arquivos ficam na pasta do projeto."))
                .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(width: 300)
    }
    private func role(_ author: GroupMessage.Author) -> String {
        switch author {
        case .you: ""
        case .team(let person): CompanionTeamCopy.short(person, en: en)
        case .bot(let id): model.project(group)?.bots.first { $0.id == id }?.job.title(en) ?? ""
        }
    }

    /// Grupo ainda sem falas: o elenco inteiro, de pé, e o que ele faz.
    private var cast: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            if members.isEmpty {
                BotFigure(look: BotLook(trait: .sprout, paint: .teal), size: 150, animates: animates)
                Text(en ? "This project has no bots yet." : "Este projeto ainda não tem bots.").font(.system(size: 26, weight: .thin))
                Button(en ? "Open project" : "Abrir o projeto", action: openProject).buttonStyle(IslandActionStyle(primary: true, height: 34))
            } else {
                GeometryReader { area in
                    let shown = members.prefix(6), size = min(190, area.size.width / CGFloat(max(3, shown.count)) * 1.24)
                    HStack(alignment: .bottom, spacing: -size * 0.02) {
                        ForEach(shown) { member in
                            VStack(spacing: 8) {
                                switch member.author {
                                case .team(let person): IslandActor(persona: person, animation: .idle, size: size, animates: animates)
                                default: BotFigure(look: member.look ?? BotLook(), size: size * 0.82, animates: animates)
                                }
                                Text(verbatim: member.name).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }.frame(height: 196).frame(maxWidth: 860)
                VStack(spacing: 8) {
                    Text(isBoard ? (en ? "The whole team in one conversation" : "A equipe toda em uma conversa só") : (en ? "\(name), all together" : "\(name), todo mundo junto")).font(.system(size: 30, weight: .thin)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(isBoard ? (en ? "You ask once, Chomp splits the work and brings it back together." : "Você pede uma vez, o Chomp divide o trabalho e junta tudo no fim.")
                                 : (en ? "Call one with @ and they hand the work to each other." : "Chame um com @ e eles passam o trabalho entre si."))
                        .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center)
                }
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Falas

    @ViewBuilder private func message(_ message: GroupMessage) -> some View {
        switch message.kind {
        case .passed(let to):
            HStack(spacing: 8) {
                face(message.author, size: 20); Image(systemName: "arrow.right").font(.system(size: 10)); face(to, size: 20)
                Text(verbatim: "\(who(message.author)) \(en ? "handed to" : "passou para") \(who(to)): \(message.text)").lineLimit(2)
            }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
        case .summary:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { face(message.author, size: 22); Text(verbatim: "\(who(message.author)) · " + (en ? "summary" : "resumo")).font(.system(size: 13, weight: .medium)) }
                AgentMarkdownView(markdown: message.text)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).dashCard()
        case .failed:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 12))
                Text(verbatim: "\(who(message.author)): \(message.text)").font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(CompanionStyle.muted).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        case .said:
            if message.author == .you {
                Text(verbatim: message.text).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).frame(maxWidth: 520, alignment: .trailing).frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    face(message.author, size: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) { Text(verbatim: who(message.author)).font(.system(size: 13, weight: .medium)); Text(verbatim: ProjectsPage.when(message.date, en)).font(.system(size: 11)).monospacedDigit().foregroundStyle(CompanionStyle.muted) }
                        AgentMarkdownView(markdown: message.text)
                    }
                    Spacer(minLength: 0)
                }.accessibilityElement(children: .combine)
            }
        }
    }
    private func writing(_ author: GroupMessage.Author) -> some View {
        HStack(spacing: 12) { face(author, size: 34); Text(verbatim: "\(who(author)) \(en ? "is writing…" : "está escrevendo…")").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
    }
    private func who(_ author: GroupMessage.Author) -> String { author == .you ? (en ? "You" : "Você") : members.first { $0.author == author }?.name ?? (en ? "Removed bot" : "Bot removido") }
    private var busy: Bool { model.writing[group] != nil }
    @ViewBuilder private func face(_ author: GroupMessage.Author, size: CGFloat) -> some View {
        switch author {
        case .team(let person): AgentRingAvatar(persona: person, size: size)
        case .bot(let id): BotRingAvatar(look: model.project(group)?.bots.first { $0.id == id }?.look ?? BotLook(), size: size)
        case .you: EmptyView()
        }
    }

    // MARK: Campo

    private var composer: some View {
        let names = members.map(\.name), typing = GroupMention.typing(in: draft, among: names)
        return VStack(alignment: .leading, spacing: 8) {
            if let typing {
                HStack(spacing: 6) {
                    ForEach(members.filter { typing.isEmpty || $0.name.range(of: typing, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }) { member in
                        Button { if let at = draft.lastIndex(of: "@") { draft = String(draft[...at]) + member.name + " " } } label: {
                            HStack(spacing: 6) { face(member.author, size: 20); Text(verbatim: member.name).font(.system(size: 12)).lineLimit(1) }.padding(.horizontal, 8).frame(height: 30).background(Color.white.opacity(0.10), in: SoftRect()).contentShape(SoftRect())
                        }.buttonStyle(PressScale())
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                TextField(en ? "Message \(name), @ to call someone" : "Mensagem para \(name), @ para chamar alguém", text: $draft, axis: .vertical).textFieldStyle(.plain).font(.system(size: 14)).lineLimit(1...6).onSubmit(send)
                HStack(spacing: 10) {
                    Text(verbatim: model.ready ? (isBoard ? (en ? "Chomp hands it out" : "O Chomp distribui") : (en ? "With @, answers who you call" : "Com @, responde quem você chamar")) : (en ? "Turn on the agent engine in Settings, AI models, for groups to answer." : "Para os grupos responderem, ligue o motor de agentes em Ajustes, Modelos de IA.")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if busy {
                        Button { model.stop(group) } label: { Image(systemName: "stop.fill").font(.system(size: 12)).foregroundStyle(CompanionStyle.ink).frame(width: 32, height: 32).background(Color.white.opacity(0.14), in: SoftRect()).contentShape(SoftRect()) }
                            .buttonStyle(PressScale()).accessibilityLabel(en ? "Stop" : "Parar").help(en ? "Stop" : "Parar")
                    } else {
                    Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .medium)).foregroundStyle(canSend ? CompanionStyle.accentOnFill : CompanionStyle.muted).frame(width: 32, height: 32).background(canSend ? CompanionStyle.accent : Color.white.opacity(0.08), in: SoftRect()).contentShape(SoftRect()) }
                        .buttonStyle(PressScale()).disabled(!canSend).accessibilityLabel(en ? "Send" : "Enviar")
                    }
                }
            }.padding(14).dashCard()
        }
    }
    private var canSend: Bool { model.ready && !busy && !members.isEmpty && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func send() { if model.send(draft, in: group) { draft = "" } }
}
