import SwiftUI

/// Primeiro uso. Cada passo grava ou executa de verdade; dá para pular e mudar depois.
struct OnboardingView: View {
    enum Step: Int, CaseIterable { case welcome, name, team, access, likes, talk, autonomy, project, widgets, watch, ready }

    @Environment(AppModel.self) private var app
    @Environment(AccountViewModel.self) private var account
    @Environment(AppRouter.self) private var router
    @State private var step = Step.welcome
    @State private var opened: Agent?
    @State private var projectName = ""
    @State private var document: LegalDocument?
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome { progress }
            Group {
                switch step {
                case .welcome: welcome
                case .talk: TalkStep(next: next)
                default: page
                }
            }
            .id(step).transition(.opacity)
        }
        .screen()
        .sheet(item: $opened) { AgentCardSheet(agent: $0) }
        .sheet(item: $document) { document in if let url = document.url { SafariPage(url: url).ignoresSafeArea() } }
    }

    private var progress: some View {
        HStack(spacing: 6) {
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 40).contentShape(Rectangle()) }.buttonStyle(.hapticPlain).foregroundStyle(Palette.muted).accessibilityLabel("Voltar")
            ForEach(Step.allCases.dropFirst(), id: \.self) { item in Capsule().fill(item.rawValue <= step.rawValue ? Palette.accent : Palette.track).frame(height: 4) }
        }
        .padding(.horizontal, 18).padding(.top, 8)
        .accessibilityElement(children: .contain).accessibilityLabel("Passo \(step.rawValue) de \(Step.allCases.count - 1)")
    }

    private func next() { move(1) }
    private func move(_ value: Int) {
        guard let target = Step(rawValue: step.rawValue + value) else { return }
        isTyping = false
        withAnimation(Motion.page) { step = target }
    }

    // MARK: 1

    private var welcome: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                floating(.rita, -120, -190, 100); floating(.gantt, 115, -150, 92)
                floating(.ada, -140, -45, 84); floating(.elinor, 120, 190, 92); floating(.toni, -100, 235, 84)
                VStack(spacing: 14) {
                    Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 124)
                    Text("HeyChomp").font(.system(size: 44, weight: .light)).accessibilityAddTraits(.isHeader)
                    Text("Uma equipe inteira no seu bolso.").font(.title3).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            if account.isAvailable, account.account == nil {
                AppleButton(onSignIn: next)
                Text(account.signInNote(english: false)).font(.footnote).foregroundStyle(account.issue == nil ? Palette.muted : Palette.destructive).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button("Usar sem conta", action: next).foregroundStyle(Palette.ink).padding(.vertical, 4)
            } else { Button("Começar", action: next).buttonStyle(.chompLarge) }
            HStack(spacing: 18) {
                ForEach(LegalDocument.allCases.filter { $0.url != nil }) { item in Button(item.title(english: false)) { document = item } }
            }
            .font(.footnote).foregroundStyle(Palette.muted)
        }
        .padding(22)
    }

    private func floating(_ agent: Agent, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) -> some View {
        AgentAvatar(agent: agent, size: size, showsRing: false).offset(x: x, y: y)
    }

    // MARK: 2 a 12

    private var page: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) { content }.padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 20).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
            VStack(spacing: 12) {
                switch step {
                case .project:
                    let name = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
                    Button(name.isEmpty ? "Criar projeto" : "Criar \(name)") { app.archive.projects.append(Project(name: String(name.prefix(60)))); next() }.buttonStyle(.chompLarge).disabled(name.isEmpty)
                    Button("Pular por agora", action: next).foregroundStyle(Palette.muted)
                case .ready:
                    Button("Abrir o HeyChomp") { Haptics.success(); app.profile.finishedOnboarding = true; Task { await app.refresh() } }.buttonStyle(.chompLarge)
                default: Button("Continuar", action: next).buttonStyle(.chompLarge)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 14)
        }
    }

    private var nameNote: String {
        !app.userName.isEmpty && app.userName == account.account?.givenName ? "É o nome que a Apple informou. Mude se quiser." : "É assim que a equipe vai falar com você. Dá para mudar em Ajustes."
    }

    private func heading(_ title: String, _ text: String? = nil) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.title.weight(.light)).accessibilityAddTraits(.isHeader)
            if let text { Text(text).font(.body).foregroundStyle(Palette.muted) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var content: some View {
        @Bindable var app = app
        switch step {
        case .name:
            Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 130)
            heading("Como você quer ser chamado?")
            VStack(spacing: 6) {
                TextField("Seu nome", text: $app.userName).textContentType(.givenName).font(.largeTitle.weight(.light)).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                    .focused($isTyping).submitLabel(.continue).onSubmit(next)
                Capsule().fill(isTyping ? Palette.accent : Palette.track).frame(width: 240, height: 2)
            }
            .padding(.top, 14)
            Text(nameNote).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .team:
            heading(app.userName.isEmpty ? "Prazer!" : "Prazer, \(app.userName).", "Esta é a sua equipe. Toque em alguém para conhecer.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(Agent.allCases) { agent in
                    Button { opened = agent } label: {
                        VStack(spacing: 6) {
                            AgentAvatar(agent: agent, size: 72)
                            Text(agent.name).font(.headline.weight(.medium))
                            Text(agent.role).font(.footnote).foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity).card()
                    }
                    .buttonStyle(.hapticPlain)
                }
            }
        case .access:
            heading("Você decide o acesso.", "Libere o que quiser agora. Dá para mudar depois.")
            VStack(spacing: 2) { AccessRows(includesAlerts: true) }.card()
            Text("Calendário, Saúde e finanças ficam guardados neste iPhone. Para responder, a equipe usa o modelo da Apple: no aparelho ou no Private Cloud Compute, a nuvem privada dela, com os dados que o pedido precisa. Os do app Saúde não vão para a nuvem.").font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .likes:
            HStack(alignment: .top, spacing: 12) {
                Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 56)
                Text("Me conta um pouco de você. A equipe usa isso para responder do seu jeito.").font(.callout).card(padding: 14)
            }
            chips("Eu curto", ["Programar", "Academia", "Ler", "Investir", "Viajar", "Cozinhar", "YouTube", "Música", "Corrida"], $app.archive.profile.likes, fill: Palette.ink, ink: .black)
            chips("Me poupa de", ["Reuniões longas", "Responder e-mail", "Planilhas", "Arquivos bagunçados"], $app.archive.profile.dislikes, fill: Color(hex: 0x4A2020), ink: Color(hex: 0xFFC9C9))
        case .autonomy:
            heading("Você escolhe o quanto a equipe age sozinha.")
            VStack(spacing: 10) { AutonomyPicker() }
            Text("Ligar, mandar mensagem e gastar sempre pedem Permitir, em qualquer nível.").font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .project:
            heading("Quer um grupo para um projeto?", "Dentro dele você cria bots com nome, rosto e trabalho.")
            TextField("Nome do projeto", text: $projectName).font(.title3).focused($isTyping)
                .padding(18).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.card))
        case .widgets:
            heading("Veja a equipe sem abrir o app.")
            HStack(spacing: 12) { AgentAvatar(agent: .gantt, size: 60); AgentAvatar(agent: .rita, size: 60); AgentAvatar(agent: .elinor, size: 60); AgentAvatar(agent: .chomp, size: 60) }
            VStack(alignment: .leading, spacing: 10) {
                Text("1. Segure um espaço vazio da tela de início.")
                Text("2. Toque em Editar e depois em Adicionar Widget.")
                Text("3. Procure por HeyChomp.")
            }
            .font(.callout).card()
            Text("Há widgets de agenda, foco, finanças e equipe. O foco também aparece na tela bloqueada.").font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .watch:
            heading("Seu Watch também faz parte da equipe.", "Fale com um agente, responda pedidos e controle o foco pelo pulso.")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64)), count: 3), spacing: 12) { ForEach(Agent.allCases) { AgentAvatar(agent: $0, size: 56) } }
                .padding(26).background(RoundedRectangle(cornerRadius: 54, style: .continuous).strokeBorder(Palette.raised, lineWidth: 8))
            Text(WatchLink.isInstalled ? "Já está instalado no seu Watch." : WatchLink.isPaired ? "Abra o app Watch no iPhone, procure HeyChomp e toque em Instalar." : "Não achei um Apple Watch pareado. Se tiver um depois, instale pelo app Watch.")
                .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .ready:
            HStack(spacing: -14) { ForEach([Agent.rita, .ada, .chomp, .gantt, .elinor, .toni]) { AgentAvatar(agent: $0, size: 62) } }
            heading(app.userName.isEmpty ? "Tudo pronto." : "Tudo pronto, \(app.userName).")
            VStack(alignment: .leading, spacing: 10) {
                if !app.profile.likes.isEmpty { Text("Gostos: \(app.profile.likes.joined(separator: ", ").lowercased())") }
                Text(app.profile.autonomy.title)
                if !app.archive.projects.isEmpty { Text("Projetos: \(app.archive.projects.map(\.name).joined(separator: ", "))") }
            }
            .font(.callout).card()
        case .welcome, .talk: EmptyView()
        }
    }

    private func chips(_ title: String, _ options: [String], _ chosen: Binding<[String]>, fill: Color, ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline).foregroundStyle(Palette.muted)
            FlowLayout(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let isOn = chosen.wrappedValue.contains(option)
                    Button {
                        if isOn { chosen.wrappedValue.removeAll { $0 == option } } else { chosen.wrappedValue.append(option) }
                    } label: {
                        Text(option).font(.callout).padding(.horizontal, 15).padding(.vertical, 11).foregroundStyle(isOn ? ink : Palette.ink)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isOn ? fill : Palette.card))
                    }
                    .buttonStyle(.hapticPlain).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Segure para falar, ou escreva. O pedido roda de verdade e fica na conversa com o Chomp.
private struct TalkStep: View {
    let next: () -> Void
    @Environment(AppModel.self) private var app
    @State private var speech = SpeechInput()
    @State private var typed = ""
    @State private var writes = false
    @State private var isHolding = false
    @FocusState private var isTyping: Bool

    private var messages: [ChatMessage] { app.conversation(.agent(.chomp)).messages }

    var body: some View {
        VStack(spacing: 18) {
            if messages.isEmpty {
                Text(writes ? "Escreva para mim." : "Segure o botão\ne fale comigo.").font(.title.weight(.light)).multilineTextAlignment(.center).padding(.top, 34)
                Text("Diga: “Me lembra de beber água a cada 2 horas”").multilineTextAlignment(.center)
                Text("funciona até sem internet").font(.footnote).foregroundStyle(Palette.muted)
                if !speech.transcript.isEmpty { Text("“\(speech.transcript)”").font(.title3).multilineTextAlignment(.center) }
                if case .failed(let reason) = speech.phase { Text(reason).font(.subheadline).foregroundStyle(Palette.destructive).multilineTextAlignment(.center) }
                Spacer()
                if writes {
                    HStack {
                        TextField("Me lembra de beber água a cada 2 horas", text: $typed, axis: .vertical).focused($isTyping).submitLabel(.send)
                        Button { send(typed) } label: { Image(systemName: "arrow.up").font(.body.weight(.semibold)).foregroundStyle(.black).frame(width: 38, height: 38).background(Circle().fill(Palette.ink)) }
                            .buttonStyle(.hapticPlain).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel("Enviar")
                    }
                    .padding(12).background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.card))
                } else { holdButton }
                HStack(spacing: 24) {
                    Button(writes ? "Prefiro falar" : "Prefiro escrever") { writes.toggle(); isTyping = writes }
                    Button("Pular", action: next)
                }
                .foregroundStyle(Palette.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(messages) { MessageRow(message: $0, showsSpeaker: true) }
                        if app.thinking != nil { ProgressView().frame(maxWidth: .infinity) }
                    }
                    .padding(.top, 30)
                }
                if app.thinking == nil {
                    Button("Continuar", action: next).buttonStyle(.chompLarge)
                    Button("Tentar outro pedido") { app.clear(.agent(.chomp)); typed = "" }.foregroundStyle(Palette.muted)
                }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
        .onDisappear { speech.stop() }
    }

    private var holdButton: some View {
        ZStack {
            Circle().fill(Palette.accent.opacity(0.14)).frame(width: 190 + 40 * speech.level, height: 190 + 40 * speech.level)
            Circle().fill(Palette.accent).frame(width: 142, height: 142)
            Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 84)
        }
        .frame(height: 230)
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in
            guard !isHolding else { return }
            isHolding = true; Haptics.tap()
            Task { await speech.start(); if !isHolding { speech.stop() } }
        }.onEnded { _ in
            isHolding = false
            let text = speech.stop()
            if !text.isEmpty { send(text) }
        })
        .accessibilityElement().accessibilityLabel(speech.phase == .listening ? "Enviar" : "Falar com o Chomp").accessibilityAddTraits(.isButton)
        .accessibilityAction {
            if speech.phase == .listening { let text = speech.stop(); if !text.isEmpty { send(text) } } else { Task { await speech.start() } }
        }
    }

    private func send(_ text: String) {
        isTyping = false
        app.send(text, to: .agent(.chomp))
    }
}

private struct AgentCardSheet: View {
    let agent: Agent

    var body: some View {
        VStack(spacing: 14) {
            AgentAvatar(agent: agent, size: 120)
            Text(agent.name).font(.title2)
            Text("Cuida de \(TeamBrain.job(agent)).").foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        }
        .padding(28).presentationDetents([.height(320)]).presentationDragIndicator(.visible).presentationBackground(Color(hex: 0x1C1C1E))
    }
}

/// Quebra os itens em linhas.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let points = place(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? points.width, height: points.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, width: bounds.width).points) { view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified) }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing; row = max(row, size.height); widest = max(widest, x - spacing)
        }
        return (points, widest, y + row)
    }
}
