import SwiftUI

/// Primeiro uso. Cada passo grava ou executa de verdade; dá para pular e mudar depois.
struct OnboardingView: View {
    enum Step: Int, CaseIterable { case welcome, name, team, access, likes, talk, autonomy, project, widgets, watch, ready }

    @Environment(AppModel.self) private var app
    @Environment(AccountViewModel.self) private var account
    @Environment(AppRouter.self) private var router
    @State private var step = Self.first
    @State private var opened: Agent?
    @State private var projectName = ""
    @State private var document: LegalDocument?
    @State private var showsStory = false
    @State private var sawStory = false
    @FocusState private var isTyping: Bool

    private static var first: Step {
        #if DEBUG
        if LaunchOptions.opensTalk { return .talk }
        #endif
        return .welcome
    }

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome { progress }
            Group {
                switch step {
                case .welcome: welcome
                case .talk: TalkStep(sawStory: sawStory, next: next) { showsStory = true }
                default: page
                }
            }
            .id(step).transition(.opacity)
        }
        .screen()
        .overlay { if showsStory { BlackHoleStoryView { showsStory = false; sawStory = true } } }
        .sheet(item: $opened) { AgentCardSheet(agent: $0) }
        .sheet(item: $document) { document in if let url = document.url { SafariPage(url: url).ignoresSafeArea() } }
    }

    private var progress: some View {
        HStack(spacing: 6) {
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 40).contentShape(Rectangle()) }.buttonStyle(.hapticPlain).foregroundStyle(Palette.muted).accessibilityLabel(tr("Voltar", "Back"))
            ForEach(Step.allCases.dropFirst(), id: \.self) { item in Capsule().fill(item.rawValue <= step.rawValue ? Palette.accent : Palette.track).frame(height: 4) }
        }
        .padding(.horizontal, 18).padding(.top, 8)
        .accessibilityElement(children: .contain).accessibilityLabel(tr("Passo \(step.rawValue) de \(Step.allCases.count - 1)", "Step \(step.rawValue) of \(Step.allCases.count - 1)"))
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
                    Text(tr("Uma equipe inteira no seu bolso.", "A whole team in your pocket.")).font(.title3).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            if account.isAvailable, account.account == nil {
                AppleButton(onSignIn: next)
                Text(account.signInNote(english: AppLanguage.english)).font(.footnote).foregroundStyle(account.issue == nil ? Palette.muted : Palette.destructive).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button(tr("Usar sem conta", "Use without an account"), action: next).foregroundStyle(Palette.ink).padding(.vertical, 4)
            } else { Button(tr("Começar", "Start"), action: next).buttonStyle(.chompLarge) }
            HStack(spacing: 18) {
                ForEach(LegalDocument.allCases.filter { $0.url != nil }) { item in Button(item.title(english: AppLanguage.english)) { document = item } }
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
                    Button(name.isEmpty ? tr("Criar projeto", "Create project") : tr("Criar \(name)", "Create \(name)")) { app.archive.projects.append(Project(name: String(name.prefix(60)))); next() }.buttonStyle(.chompLarge).disabled(name.isEmpty)
                    Button(tr("Pular por agora", "Skip for now"), action: next).foregroundStyle(Palette.muted)
                case .ready:
                    Button(tr("Abrir o HeyChomp", "Open HeyChomp")) { Haptics.success(); app.profile.finishedOnboarding = true; Task { await app.refresh() } }.buttonStyle(.chompLarge)
                default: Button(tr("Continuar", "Continue"), action: next).buttonStyle(.chompLarge)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 14)
        }
    }

    private var nameNote: String {
        !app.userName.isEmpty && app.userName == account.account?.givenName ? tr("É o nome que a Apple informou. Mude se quiser.", "This is the name Apple gave us. Change it if you like.") : tr("É assim que a equipe vai falar com você. Dá para mudar em Ajustes.", "This is what the team will call you. You can change it in Settings.")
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
            heading(tr("Como você quer ser chamado?", "What should we call you?"))
            VStack(spacing: 6) {
                TextField(tr("Seu nome", "Your name"), text: $app.userName).textContentType(.givenName).font(.largeTitle.weight(.light)).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                    .focused($isTyping).submitLabel(.continue).onSubmit(next)
                Capsule().fill(isTyping ? Palette.accent : Palette.track).frame(width: 240, height: 2)
            }
            .padding(.top, 14)
            Text(nameNote).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .team:
            heading(app.userName.isEmpty ? tr("Prazer!", "Nice to meet you!") : tr("Prazer, \(app.userName).", "Nice to meet you, \(app.userName)."), tr("Esta é a sua equipe. Toque em alguém para conhecer.", "This is your team. Tap someone to meet them."))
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
            heading(tr("Você decide o acesso.", "You decide the access."), tr("Libere o que quiser agora. Dá para mudar depois.", "Allow what you want now. You can change it later."))
            VStack(spacing: 2) { AccessRows(includesAlerts: true) }.card()
            Text(tr("Calendário, Saúde e finanças ficam guardados neste iPhone. Para responder, a equipe usa o modelo da Apple: no aparelho ou no Private Cloud Compute, a nuvem privada dela, com os dados que o pedido precisa. Os do app Saúde não vão para a nuvem.", "Calendar, Health and finances stay on this iPhone. To answer, the team uses Apple's model: on the device or in Private Cloud Compute, Apple's private cloud, with the data the request needs. Health data never goes to the cloud.")).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .likes:
            HStack(alignment: .top, spacing: 12) {
                Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 56)
                Text(tr("Me conta um pouco de você. A equipe usa isso para responder do seu jeito.", "Tell me a bit about you. The team uses it to answer your way.")).font(.callout).card(padding: 14)
            }
            chips(tr("Eu curto", "I like"), [tr("Programar", "Coding"), tr("Academia", "Gym"), tr("Ler", "Reading"), tr("Investir", "Investing"), tr("Viajar", "Travel"), tr("Cozinhar", "Cooking"), "YouTube", tr("Música", "Music"), tr("Corrida", "Running")], $app.archive.profile.likes, fill: Palette.ink, ink: .black)
            chips(tr("Me poupa de", "Spare me from"), [tr("Reuniões longas", "Long meetings"), tr("Responder e-mail", "Answering email"), tr("Planilhas", "Spreadsheets"), tr("Arquivos bagunçados", "Messy files")], $app.archive.profile.dislikes, fill: Color(hex: 0x4A2020), ink: Color(hex: 0xFFC9C9))
        case .autonomy:
            heading(tr("Você escolhe o quanto a equipe age sozinha.", "You choose how much the team does on its own."))
            VStack(spacing: 10) { AutonomyPicker() }
            Text(tr("Ligar, mandar mensagem e gastar sempre pedem Permitir, em qualquer nível.", "Calling, messaging and spending always ask you to Allow, at any level.")).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .project:
            heading(tr("Quer um grupo para um projeto?", "Want a group for a project?"), tr("Dentro dele você cria bots com nome, rosto e trabalho.", "Inside it you create bots with a name, a face and a job."))
            TextField(tr("Nome do projeto", "Project name"), text: $projectName).font(.title3).focused($isTyping)
                .padding(18).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.card))
        case .widgets:
            heading(tr("Veja a equipe sem abrir o app.", "See the team without opening the app."))
            HStack(spacing: 12) { AgentAvatar(agent: .gantt, size: 60); AgentAvatar(agent: .rita, size: 60); AgentAvatar(agent: .elinor, size: 60); AgentAvatar(agent: .chomp, size: 60) }
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("1. Segure um espaço vazio da tela de início.", "1. Touch and hold an empty spot on the Home Screen."))
                Text(tr("2. Toque em Editar e depois em Adicionar Widget.", "2. Tap Edit, then Add Widget."))
                Text(tr("3. Procure por HeyChomp.", "3. Search for HeyChomp."))
            }
            .font(.callout).card()
            Text(tr("Há widgets de agenda, foco, finanças e equipe. O foco também aparece na tela bloqueada.", "There are widgets for calendar, focus, finances and team. Focus also shows on the Lock Screen.")).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .watch:
            heading(tr("Seu Watch também faz parte da equipe.", "Your Watch is on the team too."), tr("Fale com um agente, responda pedidos e controle o foco pelo pulso.", "Talk to an agent, answer requests and control focus from your wrist."))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64)), count: 3), spacing: 12) { ForEach(Agent.allCases) { AgentAvatar(agent: $0, size: 56) } }
                .padding(26).background(RoundedRectangle(cornerRadius: 54, style: .continuous).strokeBorder(Palette.raised, lineWidth: 8))
            Text(WatchLink.isInstalled ? tr("Já está instalado no seu Watch.", "Already installed on your Watch.") : WatchLink.isPaired ? tr("Abra o app Watch no iPhone, procure HeyChomp e toque em Instalar.", "Open the Watch app on your iPhone, find HeyChomp and tap Install.") : tr("Não achei um Apple Watch pareado. Se tiver um depois, instale pelo app Watch.", "I didn't find a paired Apple Watch. If you get one later, install it from the Watch app."))
                .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        case .ready:
            HStack(spacing: -14) { ForEach([Agent.rita, .ada, .chomp, .gantt, .elinor, .toni]) { AgentAvatar(agent: $0, size: 62) } }
            heading(app.userName.isEmpty ? tr("Tudo pronto.", "All set.") : tr("Tudo pronto, \(app.userName).", "All set, \(app.userName)."))
            VStack(alignment: .leading, spacing: 10) {
                if !app.profile.likes.isEmpty { Text(tr("Gostos: \(app.profile.likes.joined(separator: ", ").lowercased())", "Likes: \(app.profile.likes.joined(separator: ", ").lowercased())")) }
                Text(app.profile.autonomy.title)
                if !app.archive.projects.isEmpty { Text(tr("Projetos: \(app.archive.projects.map(\.name).joined(separator: ", "))", "Projects: \(app.archive.projects.map(\.name).joined(separator: ", "))")) }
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


private struct TalkStep: View {
    let sawStory: Bool
    let next: () -> Void
    let onStory: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.isSceneCaptured) private var isShared
    @State private var speech = SpeechInput()
    @State private var typed = ""
    @State private var writes = false
    /// Volta sozinho a `false` quando o sistema toma o toque, como no pedido de permissão.
    @GestureState private var isHolding = false
    @State private var hint: String?
    @FocusState private var isTyping: Bool

    private var messages: [ChatMessage] { app.conversation(.agent(.chomp)).messages }

    var body: some View {
        VStack(spacing: 18) {
            if messages.isEmpty {
                Text(writes ? tr("Escreva para mim.", "Write to me.") : tr("Segure o botão\ne fale comigo.", "Hold the button\nand talk to me.")).font(.title.weight(.light)).multilineTextAlignment(.center).padding(.top, 34)
                Text(sawStory ? tr("Agora um de verdade:\n“Me lembra de beber água a cada 2 horas”", "Now a real one:\n“Remind me to drink water every 2 hours”")
                     : writes ? tr("Pergunte: “Como funcionam os buracos negros?”", "Ask: “How do black holes work?”") : tr("Diga: “Como funcionam os buracos negros?”", "Say: “How do black holes work?”")).multilineTextAlignment(.center)
                Text(tr("funciona até sem internet", "works even offline")).font(.footnote).foregroundStyle(Palette.muted)
                if !speech.transcript.isEmpty { Text("“\(speech.transcript)”").font(.title3).multilineTextAlignment(.center) }
                if case .failed(let reason) = speech.phase { Text(reason).font(.subheadline).foregroundStyle(Palette.destructive).multilineTextAlignment(.center) }
                else if isShared, !writes { Text(SpeechInput.sharedNotice).font(.subheadline).foregroundStyle(Palette.warning).multilineTextAlignment(.center) }
                Spacer()
                if writes {
                    HStack {
                        TextField(sawStory ? tr("Me lembra de beber água a cada 2 horas", "Remind me to drink water every 2 hours") : tr("Como funcionam os buracos negros?", "How do black holes work?"), text: $typed, axis: .vertical).focused($isTyping).submitLabel(.send)
                        Button { send(typed, spoken: false) } label: { Image(systemName: "arrow.up").font(.body.weight(.semibold)).foregroundStyle(.black).frame(width: 38, height: 38).background(Circle().fill(Palette.ink)) }
                            .buttonStyle(.hapticPlain).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel(tr("Enviar", "Send"))
                    }
                    .padding(12).background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.card))
                } else { holdButton }
                HStack(spacing: 24) {
                    Button(writes ? tr("Prefiro falar", "I'd rather talk") : tr("Prefiro escrever", "I'd rather type")) { writes.toggle(); isTyping = writes }
                    Button(sawStory ? tr("Continuar", "Continue") : tr("Pular", "Skip"), action: next)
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
                    Button(tr("Continuar", "Continue"), action: next).buttonStyle(.chompLarge)
                    Button(tr("Tentar outro pedido", "Try another request")) { app.clear(.agent(.chomp)); typed = "" }.foregroundStyle(Palette.muted)
                }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
        .onChange(of: isHolding) { _, holds in if holds { begin() } else { release() } }
        .onChange(of: speech.phase) { _, phase in if phase == .listening { Haptics.press() } }
        .task {
            // Pede antes do primeiro toque: assim o aviso do sistema não toma o dedo do botão.
            if !SpeechInput.isAllowed, !SpeechInput.wasDenied { _ = await SpeechInput.requestAccess() }
            StorySound.prepare(calm: calm)
            await SpeechText.prepare()
        }
        .onDisappear { speech.stop() }
    }

    private var isListening: Bool { speech.phase == .listening }

    private var holdButton: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Palette.accent.opacity(isListening ? 0.24 : 0.12)).frame(width: 176, height: 176).scaleEffect(isListening ? 1.12 + 0.3 * speech.level : 1)
                Circle().stroke(Palette.accent, lineWidth: isListening ? 4 : 0).frame(width: 176, height: 176).scaleEffect(isListening ? 1.12 + 0.3 * speech.level : 1)
                Circle().fill(Palette.accent).frame(width: 142, height: 142)
                Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 84)
            }
            .scaleEffect(isHolding ? 1.08 : 1)
            .animation(.spring(duration: 0.25), value: isHolding).animation(.easeOut(duration: 0.12), value: speech.level).animation(.easeOut(duration: 0.2), value: speech.phase)
            .frame(height: 240).contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($isHolding) { _, holds, _ in holds = true })
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(status(now: context.date)).font(.headline).monospacedDigit().foregroundStyle(isListening ? Palette.accent : Palette.muted)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(isListening ? tr("Enviar", "Send") : tr("Falar com o Chomp", "Talk to Chomp")).accessibilityAddTraits(.isButton)
        .accessibilityAction { if isListening { release() } else { begin() } }
    }

    private func status(now: Date) -> String {
        switch speech.phase {
        case .opening: return tr("Abrindo o microfone", "Opening the microphone")
        case .listening:
            let seconds = speech.startedAt.map { max(0, Int(now.timeIntervalSince($0))) } ?? 0
            return tr("Ouvindo", "Listening") + " · 0:\(String(format: "%02d", min(59, seconds)))"
        case .closing: return tr("Entendendo", "Understanding")
        case .idle, .failed: return hint ?? tr("Segure para falar", "Hold to talk")
        }
    }

    private func begin() {
        hint = nil
        Haptics.tap()
        let asks = !SpeechInput.isAllowed
        Task {
            await speech.start()
            // O pedido de permissão tirou o dedo do botão: fica pronto para a próxima.
            if asks, isListening, !isHolding { speech.stop(); hint = tr("Pronto. Agora segure e fale.", "Ready. Now hold and talk.") }
        }
    }

    private func release() {
        guard isListening else {
            // Soltou antes de abrir.
            if speech.phase == .opening, SpeechInput.isAllowed { speech.stop(); hint = tr("Segure até sentir vibrar e fale", "Hold until it vibrates, then talk") }
            return
        }
        Haptics.tap()
        Task {
            let text = await speech.finishListening()
            if !text.isEmpty { send(text, spoken: true) }
        }
    }

    private func send(_ text: String, spoken: Bool) {
        isTyping = false
        if BlackHoleStory.answers(text) {
            typed = ""
            // Espera o teclado descer: a foto que o buraco suga é da tela inteira.
            Task { if !spoken { try? await Task.sleep(for: .milliseconds(450)) }; onStory() }
            return
        }
        app.send(text, to: .agent(.chomp))
    }
}

private struct AgentCardSheet: View {
    let agent: Agent

    var body: some View {
        VStack(spacing: 14) {
            AgentAvatar(agent: agent, size: 120)
            Text(agent.name).font(.title2)
            Text(tr("Cuida de \(TeamBrain.job(agent)).", "Takes care of \(TeamBrain.job(agent)).")).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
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
