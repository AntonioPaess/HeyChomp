import SwiftUI

/// A apresentação: treze passos, uma ideia por tela (boards MacOnboarding 1 a 3 e MacPermissoes).
/// Tudo o que ela mostra acontece de verdade, menos o pedido de permissão, que diz ser um exemplo.
struct CompanionOnboardingView: View {
    @StateObject private var model: OnboardingViewModel
    @StateObject private var providers: ProvidersViewModel
    @ObservedObject private var projects: ProjectsViewModel
    @EnvironmentObject private var preferences: CompanionPreferences
    @EnvironmentObject private var codex: CodexUsageViewModel
    @EnvironmentObject private var usage: AIUsageViewModel
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.islandPreview) private var preview
    @Environment(AccountViewModel.self) private var account: AccountViewModel?
    private let clipboard: ClipboardViewModel?
    private let calendar: CalendarViewModel?
    private let chat: LocalChatViewModel?
    private let activation: ActivationController?
    private let access: MacAccessService
    @StateObject private var lesson: VoiceLesson
    @State private var met: LocalChatPersona?
    @State private var answered = false
    @State private var decision: Bool?
    @State private var arrived = false
    @State private var explained = false
    @FocusState private var typing: Bool

    init(defaults: UserDefaults = .standard, initialStep: OnboardingStep? = nil, clipboard: ClipboardViewModel? = nil, calendar: CalendarViewModel? = nil,
         chat: LocalChatViewModel? = nil, activation: ActivationController? = nil, access: MacAccessService = .none, projects: ProjectsViewModel = .shared,
         providers: @autoclosure @escaping () -> ProvidersViewModel = .production()) {
        _model = StateObject(wrappedValue: OnboardingViewModel(defaults: defaults, initialStep: initialStep))
        _providers = StateObject(wrappedValue: providers())
        _lesson = StateObject(wrappedValue: {
            let lesson = VoiceLesson(defaults: defaults)
            lesson.busy = { [weak activation] in activation?.usesMicrophone == true || DictationController.shared.phase != .idle }
            return lesson
        }())
        self.projects = projects; self.clipboard = clipboard; self.calendar = calendar; self.chat = chat; self.activation = activation
        self.access = access
    }

    private var en: Bool { preferences.introductionLanguage == .english }
    /// Alguma IA pronta para responder.
    private var connected: Bool { providers.rows.contains(where: OnboardingViewModel.answers) }
    private var moves: Bool { preferences.characterMotion && !preferences.usesReducedMotion && !reducedMotion && !preview }
    private var name: String { AboutPerson.clean(model.about.name) }

    var body: some View {
        VStack(spacing: 0) {
            top
            GeometryReader { proxy in
                ScrollView {
                    page.frame(maxWidth: 720).padding(.horizontal, 40).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: proxy.size.height)
                        .id(model.step).transition(.opacity.combined(with: .offset(x: moves ? 18 : 0)))
                }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            }
            bottom
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(CompanionStyle.ink).background(Color.black.ignoresSafeArea())
        .animation(moves ? .spring(response: 0.5, dampingFraction: 0.88) : nil, value: model.step)
        // Procura as IAs desde a primeira tela: na hora de conectar, a resposta já está pronta.
        .task { if !preview { await providers.load() } }
        // Os níveis guardados chegam depois da busca; sem isto, "Continuar" passaria por cima deles.
        .onChange(of: providers.accessLevels) { _, saved in model.readLevel(saved) }
        // Sair da etapa, por qualquer caminho, fecha o microfone.
        .onChange(of: model.step) { lesson.stop() }
        .onDisappear { lesson.stop(); LessonPlayer.shared.stop() }
        .onAppear { model.loadTools(usage: usage, clipboard: clipboard); model.readLevel(providers.accessLevels); calendar?.prepare() }
    }

    // MARK: moldura

    private var top: some View {
        HStack {
            if model.step != .welcome {
                Button { model.back() } label: { Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 34, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(PressScale()).foregroundStyle(CompanionStyle.muted).accessibilityLabel(en ? "Back" : "Voltar")
            }
            Spacer()
            if model.step != .welcome {
                HStack(spacing: 5) {
                    ForEach(OnboardingStep.allCases, id: \.self) { step in Capsule().fill(step.rawValue <= model.step.rawValue ? CompanionStyle.accent : Color.white.opacity(0.2)).frame(width: 20, height: 4) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(en ? "Step \(model.step.rawValue + 1) of \(OnboardingStep.allCases.count)" : "Passo \(model.step.rawValue + 1) de \(OnboardingStep.allCases.count)")
            }
        }.frame(height: 30).padding(.horizontal, 28).padding(.top, 22)
    }

    /// A abertura oferece o login; sem ele (já entrou, ou versão sem login) fica o botão de sempre.
    private var login: AccountViewModel? { model.step == .welcome && account?.isAvailable == true && account?.account == nil ? account : nil }

    private var bottom: some View {
        ZStack(alignment: .bottom) {
            if let login { signIn(login) } else {
                VStack(spacing: 14) {
                    if model.step == .welcome, let signed = account?.account {
                        Label(signed.summary(english: en), systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                    }
                    Button(action: advance) { Text(verbatim: action) }.buttonStyle(OnboardingActionStyle()).disabled(blocked)
                        // Em "Fale comigo", Return envia a mensagem.
                        .keyboardShortcut(model.step == .talk ? nil : .defaultAction)
                }
            }
            if canSkip {
                HStack { Spacer(); Button(skipTitle, action: skip).buttonStyle(.plain).font(.system(size: 14)).foregroundStyle(CompanionStyle.muted) }.frame(maxWidth: 720).frame(height: login == nil ? 46 : 30)
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 40).padding(.top, 14).padding(.bottom, 44)
    }

    /// Opcional: sem conta o app funciona inteiro.
    private func signIn(_ account: AccountViewModel) -> some View {
        VStack(spacing: 0) {
            AppleSignInButton { if account.finishSignIn($0) { model.next() } }.frame(width: 300, height: 46)
            Text(verbatim: account.signInNote(english: en)).font(.system(size: 12.5)).foregroundStyle(account.issue == nil ? AnyShapeStyle(CompanionStyle.muted) : AnyShapeStyle(.red))
                .multilineTextAlignment(.center).frame(maxWidth: 480, minHeight: 34).padding(.top, 8)
            Button(en ? "Use without an account" : "Usar sem conta", action: advance).buttonStyle(.plain).font(.system(size: 14)).frame(height: 30).contentShape(Rectangle())
        }
    }

    private var skipTitle: String {
        switch model.step {
        case .welcome: en ? "Skip introduction" : "Pular apresentação"
        case .voice: en ? "Set up later" : "Configurar depois"
        default: en ? "Skip" : "Pular"
        }
    }

    private var action: String {
        switch model.step {
        case .welcome: en ? "Start" : "Começar"
        case .connect where !connected: en ? "Continue without an AI" : "Continuar sem IA"
        case .voice where lesson.phase == .intro: lesson.learned.isEmpty ? (en ? "Start" : "Começar") : (en ? "Teach again" : "Ensinar de novo")
        case .talk where answered: en ? "Nice, next" : "Legal, próximo"
        case .explain where !explained: en ? "Watch Chomp draw" : "Ver o Chomp desenhar"
        case .project where model.createdProject == nil && !model.cleanProject.isEmpty: en ? "Create \(model.cleanProject)" : "Criar \(model.cleanProject)"
        case .ready: en ? "Open HeyChomp" : "Abrir o HeyChomp"
        default: en ? "Continue" : "Continuar"
        }
    }
    private var blocked: Bool { model.step == .name && name.isEmpty || providers.signingIn != nil && model.step == .connect || model.step == .voice && lesson.phase != .intro && lesson.phase != .done }
    private var canSkip: Bool {
        switch model.step {
        // Quem abriu "Rever" em Ajustes já conhece o app.
        case .welcome: !name.isEmpty
        case .name: name.isEmpty
        case .voice: lesson.phase != .done
        case .explain: !explained
        case .project: model.createdProject == nil && !model.cleanProject.isEmpty
        default: false
        }
    }
    private func skip() {
        if model.step == .welcome { finish(); return }
        if model.step == .project { model.projectName = "" }
        model.next()
    }

    private func advance() {
        switch model.step {
        case .explain where !explained: playLesson()
        case .connect:
            if connected { providers.engineOn = true }
            model.next()
        case .autonomy:
            Task { await model.applyLevel(providers) }
            model.next()
        case .project: model.createProject(in: projects, en: en); model.next()
        case .voice where lesson.phase == .intro: lesson.begin(name: name, en: en)
        case .ready: finish()
        default: model.next()
        }
    }
    /// A aula passa por cima da tela; ao fechar, por qualquer caminho, a apresentação segue daqui.
    private func playLesson() {
        LessonPlayer.shared.play(.blackHole, english: en, calm: !preferences.characterMotion || preferences.usesReducedMotion || reducedMotion) { _ in explained = true }
    }
    private func finish() {
        model.complete(preferences: preferences, usage: usage, codex: codex, clipboard: clipboard)
    }

    // MARK: telas

    @ViewBuilder private var page: some View {
        switch model.step {
        case .welcome: welcome
        case .name: naming
        case .team: team
        case .place: place
        case .likes: likes
        case .connect: connecting
        case .access: OnboardingAccess(service: access, en: en, clipboard: $model.allowClipboard)
        case .voice: OnboardingVoice(lesson: lesson, en: en, animates: moves)
        case .talk:
            if let chat, let activation { OnboardingTalk(chat: chat, activation: activation, connected: connected, en: en, answered: $answered) { model.go(.connect) } }
        case .explain: explaining
        case .approval: approval
        case .autonomy: autonomy
        case .project: project
        case .ready: ready
        }
    }

    private var welcome: some View {
        ZStack {
            floating(.rita, -285, -135, 138, -10); floating(.gantt, 270, -150, 130, 8); floating(.ada, -265, 125, 122, 5)
            floating(.elinor, 245, 150, 132, -6); floating(.toni, 370, 0, 112, 0)
            VStack(spacing: 14) {
                FollowingPointer(enabled: moves) { pointer in CompanionCharacter(size: 150, avatar: .sig, animates: moves, gaze: pointer, animation: .hello) }.frame(width: 190, height: 176)
                Text(verbatim: "HeyChomp").font(.system(size: 44, weight: .light)).accessibilityAddTraits(.isHeader)
                Text(en ? "A whole team inside your Mac." : "Uma equipe inteira dentro do seu Mac.").font(.system(size: 17)).foregroundStyle(CompanionStyle.ink.opacity(0.8))
            }
        }
        .frame(maxWidth: .infinity).frame(height: 460)
        .onAppear { withAnimation(moves ? .spring(duration: 0.9, bounce: 0.35).delay(0.25) : nil) { arrived = true } }
    }
    private func floating(_ persona: LocalChatPersona, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tilt: Double) -> some View {
        let here = arrived || !moves
        return AgentPortrait(persona: persona, size: size).rotationEffect(.degrees(tilt)).scaleEffect(here ? 1 : 0.4).opacity(here ? 1 : 0).offset(x: here ? x : x * 0.4, y: here ? y : y * 0.4).accessibilityHidden(true)
    }

    /// Uma pergunta só. O nome aparece grande, como a equipe vai usar.
    private var naming: some View {
        VStack(spacing: 0) {
            FollowingPointer(enabled: moves) { pointer in CompanionCharacter(size: 132, avatar: .sig, animates: moves, gaze: pointer, animation: .wink) }.frame(width: 170, height: 152)
            OnboardingHeading(title: en ? "What should we call you?" : "Como você quer ser chamado?").padding(.top, 14)
            TextField(en ? "Your name" : "Seu nome", text: $model.about.name, prompt: Text(en ? "Your name" : "Seu nome").foregroundStyle(Color.white.opacity(0.28)))
                .textFieldStyle(.plain).font(.system(size: name.count > 14 ? 28 : 44, weight: .light)).multilineTextAlignment(.center).focused($typing)
                .frame(width: 460, height: 64).padding(.top, 34)
            Capsule().fill(typing ? CompanionStyle.accent : Color.white.opacity(0.2)).frame(width: name.count > 14 ? 440 : 300, height: 2)
            Text(verbatim: nameNote).font(.system(size: 14)).foregroundStyle(CompanionStyle.muted).padding(.top, 16)
        }.onAppear { model.suggestName(apple: account?.account?.givenName ?? "", mac: MacAccount.firstName()); typing = true }
    }
    private var nameNote: String {
        switch model.nameOrigin {
        case .apple: en ? "This is the name Apple gave us. Change it if you like." : "É o nome que a Apple informou. Mude se quiser."
        case .mac: en ? "Taken from this Mac's user. Change it if you like." : "É o nome do usuário deste Mac. Mude se quiser."
        case nil: en ? "It's how the team will talk to you. You can change it in Settings." : "É assim que a equipe vai falar com você. Dá para mudar em Ajustes."
        }
    }

    private var team: some View {
        VStack(spacing: 34) {
            OnboardingHeading(title: name.isEmpty ? (en ? "This is your team." : "Esta é a sua equipe.") : (en ? "Nice to meet you, \(name). This is your team." : "Prazer, \(name). Esta é a sua equipe."))
            HStack(alignment: .top, spacing: 8) {
                ForEach([LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni], id: \.self) { persona in
                    Button { met = persona } label: {
                        VStack(spacing: 8) {
                            AgentRingAvatar(persona: persona, size: 88).scaleEffect(met == persona && moves ? 1.08 : 1)
                            Text(verbatim: persona.title).font(.system(size: 15))
                            Text(verbatim: job(persona)).font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).onHover { if $0 { met = persona } }.accessibilityHint(CompanionTeamProfile.of(persona, en: en).intro)
                }
            }.animation(moves ? .spring(duration: 0.3, bounce: 0.4) : nil, value: met)
            Group {
                if let met { OnboardingSpeech(text: CompanionTeamProfile.of(met, en: en).intro) }
                else { Text(en ? "Hover over each one: they introduce themselves." : "Passe o mouse em cada um: eles se apresentam.").font(.system(size: 14)).foregroundStyle(CompanionStyle.muted) }
            }.frame(height: 72)
        }
    }
    private func job(_ persona: LocalChatPersona) -> String {
        switch persona {
        case .sig: en ? "coordinates" : "coordena"
        case .rita: en ? "focus and health" : "foco e saúde"
        case .ada: en ? "code and AI" : "código e IA"
        case .gantt: en ? "calendar" : "agenda"
        case .elinor: en ? "finances" : "finanças"
        case .toni: en ? "assistant" : "assistente"
        }
    }

    private var place: some View {
        VStack(spacing: 26) {
            OnboardingHeading(title: en ? "Where do you want Chomp?" : "Onde você quer o Chomp?", detail: en ? "It changes right away. You can switch later in Settings." : "Muda na hora. Dá para trocar depois, em Ajustes.")
            HStack(alignment: .top, spacing: 10) {
                ForEach(CompanionPlacement.allCases) { place in
                    let on = (preferences.savedPlacement ?? .notch) == place, shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                    Button { preferences.savedPlacement = place } label: {
                        VStack(spacing: 9) {
                            PlacementMiniature(place: place).frame(height: 84)
                            Text(verbatim: short(place)).font(.system(size: 13.5))
                        }.padding(10).frame(maxWidth: .infinity)
                            .background(on ? AnyShapeStyle(CompanionStyle.accent.opacity(0.08)) : AnyShapeStyle(Color.white.opacity(0.06)), in: shape)
                            .overlay { shape.strokeBorder(on ? CompanionStyle.accent : Color.white.opacity(0.1), lineWidth: 1) }.contentShape(shape)
                    }.buttonStyle(PressScale()).accessibilityLabel(place.title(en)).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text(verbatim: sentence((preferences.savedPlacement ?? .notch).detail(en))).font(.system(size: 14)).foregroundStyle(CompanionStyle.ink.opacity(0.8))
        }
    }
    private func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() + "." }
    private func short(_ place: CompanionPlacement) -> String {
        switch place {
        case .notch: "Notch"
        case .bubble: en ? "Bubble" : "Bolha"
        case .cursor: "Cursor"
        case .side: en ? "Side" : "Lateral"
        case .menuBar: en ? "Menu bar" : "Barra"
        }
    }

    private var likes: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 14) {
                AgentPortrait(persona: .sig, size: 60)
                OnboardingSpeech(text: en ? "Tell me a little about you. The team uses this to answer your way." : "Me conta um pouco de você. A equipe usa isso para responder do seu jeito.")
            }
            AboutPersonPicker(about: $model.about, en: en)
            Text(en ? "Your name and these choices go along in your conversations, to the AI you connect next. Change them in Settings › Account." : "Seu nome e estas escolhas vão junto nas conversas, para a IA que você conectar a seguir. Para mudar: Ajustes › Conta.")
                .font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var connecting: some View {
        VStack(spacing: 20) {
            OnboardingHeading(title: en ? "Connect an AI" : "Conecte uma IA", detail: en ? "The team answers with the subscription you already have. One is enough to start." : "A equipe responde com a assinatura que você já tem. Uma basta para começar.")
            OnboardingConnect(model: providers, en: en)
            HStack(spacing: 14) {
                Text(en ? "Show how much of each AI you have used" : "Mostrar quanto você já usou de cada IA").font(.system(size: 13.5))
                Text(en ? "read on this Mac" : "lido neste Mac").font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
                Spacer(); Toggle(en ? "Show AI usage" : "Mostrar o uso das IAs", isOn: $model.allowUsage).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }.padding(.horizontal, 16)
            if let calendar { OnboardingSources(calendar: calendar, en: en) }
        }
    }

    /// Uma pergunta difícil, e o Chomp desenha a resposta na tela.
    private var explaining: some View {
        VStack(spacing: 24) {
            CompanionCharacter(size: 150, avatar: .sig, animates: moves, animation: explained ? .proud : .hello).frame(width: 190, height: 170)
            OnboardingHeading(title: en ? "I explain by drawing." : "Eu explico desenhando.", detail: explained ? (en ? "That was the black hole lesson. Want to see it again?" : "Essa foi a aula do buraco negro. Quer ver de novo?") : (en ? "Here is a hard question. It takes less than a minute." : "Uma pergunta difícil, para começar. Leva menos de um minuto."))
            if explained {
                Button(en ? "Watch again" : "Ver de novo", action: playLesson).buttonStyle(IslandActionStyle(height: 34)).fixedSize()
            } else {
                Text(verbatim: "“\(Lesson.blackHole.title.text(en))”").font(.system(size: 22, weight: .light))
            }
            Text(en ? "Your windows don't move. If you allowed screen access, the ending plays with a picture of your screen that stays in memory and is thrown away. Esc closes it." : "Suas janelas não saem do lugar. Se você liberou o acesso à tela, o final brinca com uma foto dela, que fica só na memória e é descartada. Esc fecha.")
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).frame(maxWidth: 520)
        }
    }

    private var approval: some View {
        VStack(spacing: 18) {
            OnboardingHeading(title: en ? "Nothing goes out without you." : "Nada sai sem você.", detail: en ? "Sending, paying, deleting and publishing always ask. Try it: this one is just an example." : "Enviar, pagar, apagar e publicar sempre pedem. Experimente: este é só um exemplo.")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) { AgentRingAvatar(persona: .gantt, size: 28); Text(en ? "Gantt wants to send an e-mail" : "Gantt quer enviar um e-mail").font(.system(size: 14)); Spacer(); Text(en ? "example" : "exemplo").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                Text(verbatim: en ? "To team@company.com · “Tomorrow's review agenda”" : "Para time@empresa.com · “Pauta da revisão de amanhã”").font(.system(size: 15))
                HStack(spacing: 8) {
                    Button(en ? "Allow" : "Permitir") { decision = true }.buttonStyle(IslandActionStyle(primary: true, height: 34))
                    Button(en ? "Deny" : "Negar") { decision = false }.buttonStyle(IslandActionStyle(height: 34))
                }.padding(.top, 4)
            }
            .padding(18).frame(maxWidth: 540).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(CompanionStyle.accent.opacity(0.4), lineWidth: 1) }
            Text(verbatim: decision == nil ? " " : decision == true ? (en ? "For real, only now would it be sent." : "De verdade, só agora ele seria enviado.") : (en ? "Denied: nothing happens, and Gantt is told." : "Negado: nada acontece, e o Gantt fica sabendo."))
                .font(.system(size: 14)).foregroundStyle(CompanionStyle.accentInk)
            if let label = activation?.companionShortcut?.label {
                HStack(spacing: 7) {
                    Text(en ? "Press" : "Aperte"); Text(verbatim: label).foregroundStyle(CompanionStyle.ink).padding(.horizontal, 9).padding(.vertical, 3).background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
                    Text(en ? "in any app to call Chomp and see what is waiting." : "em qualquer app para chamar o Chomp e ver o que espera você.")
                }.font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
        }
    }

    private var autonomy: some View {
        VStack(spacing: 22) {
            OnboardingHeading(title: en ? "You choose how much the team does alone." : "Você escolhe o quanto a equipe age sozinha.",
                              detail: model.level == nil ? (en ? "Each agent already has its own level. Choose only to make them all equal." : "Cada agente já tem o seu nível. Escolha só se quiser igualar todos.") : nil)
            VStack(spacing: 10) {
                OnboardingChoice(title: en ? "Always ask" : "Sempre perguntar", detail: en ? "before anything, even reading" : "antes de tudo, até de ler", on: model.level == .askAlways) { model.choose(.askAlways) }
                OnboardingChoice(title: en ? "Read alone, ask to change" : "Ler sozinha, perguntar para mudar", detail: en ? "looks at your calendar and files; any change asks" : "consulta agenda e arquivos; qualquer mudança pede", tag: en ? "recommended" : "recomendado", on: model.level == .readAllowed) { model.choose(.readAllowed) }
                OnboardingChoice(title: en ? "Do it and tell me later" : "Fazer e me contar depois", detail: en ? "paying, sending, deleting and publishing still ask" : "pagar, enviar, apagar e publicar ainda pedem", on: model.level == .allowed) { model.choose(.allowed) }
            }.frame(maxWidth: 600)
            Text(en ? "For the six of the team. Change it for each one in Settings." : "Vale para os seis da equipe. Em Ajustes dá para mudar um por um.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
        }
    }

    private var project: some View {
        VStack(spacing: 24) {
            OnboardingHeading(title: en ? "Want a group for a project?" : "Quer um grupo para um projeto?", detail: en ? "The Board, with the whole team, is already there." : "A Diretoria, com a equipe toda, já está pronta.")
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: -10) { ForEach([LocalChatPersona.sig, .rita, .ada, .gantt, .elinor, .toni], id: \.self) { AgentRingAvatar(persona: $0, size: 34) } }
                    Text(en ? "Board" : "Diretoria").font(.system(size: 16)).padding(.top, 4)
                    Text(en ? "6 agents · ready" : "6 agentes · pronta").font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
                }.padding(18).frame(width: 220, alignment: .leading).frame(maxHeight: .infinity, alignment: .topLeading).background(Color.white.opacity(0.05), in: card).overlay { card.strokeBorder(Color.white.opacity(0.1), lineWidth: 1) }
                VStack(alignment: .leading, spacing: 12) {
                    if let created = model.createdProject {
                        Label { Text(verbatim: en ? "\(created) created. It's in Projects." : "\(created) criado. Está em Projetos.") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(CompanionStyle.accent) }.font(.system(size: 15))
                    } else {
                        TextField(en ? "Project name" : "Nome do projeto", text: $model.projectName).textFieldStyle(.plain).font(.system(size: 15)).padding(.horizontal, 13).frame(height: 42).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        Text(en ? "Click to choose. Later you can create as many as you want, in Projects." : "Clique para escolher. Depois você cria quantos quiser, em Projetos.").font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), alignment: .leading, spacing: 6) { ForEach(model.suggestions(en), id: \.job) { bot in
                            let on = model.takes(bot)
                            Button { model.toggled.formSymmetricDifference([bot.job]) } label: {
                                HStack(spacing: 8) { BotRingAvatar(look: BotLook(trait: bot.job.trait, paint: bot.paint), size: 34); Text(verbatim: bot.name).font(.system(size: 13)).lineLimit(1) }
                                    .padding(6).frame(maxWidth: .infinity, alignment: .leading).opacity(on ? 1 : 0.4)
                                    .background(Color.white.opacity(on ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle())
                            }.buttonStyle(PressScale()).help(bot.brief).accessibilityAddTraits(on ? .isSelected : [])
                        } }
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(CompanionStyle.accent.opacity(0.06), in: card).overlay { card.strokeBorder(CompanionStyle.accent, lineWidth: 1) }
            }.fixedSize(horizontal: false, vertical: true)
            Text(en ? "Bots read only the folder you choose for them, later, in Projects." : "Os bots só leem a pasta que você escolher para eles, depois, em Projetos.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
        }
    }
    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private var ready: some View {
        VStack(spacing: 20) {
            HStack(spacing: -14) {
                AgentRingAvatar(persona: .rita, size: 66); AgentRingAvatar(persona: .ada, size: 66)
                CompanionCharacter(size: 104, avatar: .sig, animates: moves, animation: .proud).frame(width: 124, height: 118).zIndex(1)
                AgentRingAvatar(persona: .gantt, size: 66); AgentRingAvatar(persona: .elinor, size: 66); AgentRingAvatar(persona: .toni, size: 66)
            }
            OnboardingHeading(title: name.isEmpty ? (en ? "All set." : "Tudo pronto.") : (en ? "All set, \(name)." : "Tudo pronto, \(name)."))
            VStack(alignment: .leading, spacing: 11) {
                let ais = providers.rows.filter(OnboardingViewModel.answers).map(\.title)
                fact(!ais.isEmpty, ais.isEmpty ? (en ? "No AI connected yet: Settings › AIs" : "Nenhuma IA conectada ainda: conecte em Ajustes") : (en ? "Answers with \(ais.joined(separator: ", "))" : "Responde com \(ais.joined(separator: ", "))"))
                fact(true, (en ? "Chomp: " : "Chomp: ") + (preferences.savedPlacement ?? .notch).title(en).lowercased())
                if let label = activation?.voiceShortcut?.label { fact(true, en ? "Hold \(label) to talk, in any app" : "Segure \(label) para falar, em qualquer app") }
                if let created = model.createdProject { fact(true, en ? "Project \(created) created" : "Projeto \(created) criado") }
            }.padding(20).background(Color.white.opacity(0.05), in: card).overlay { card.strokeBorder(Color.white.opacity(0.1), lineWidth: 1) }
            Text(en ? "To see this again: Settings › General › Introduction." : "Para rever: Ajustes › Geral › Apresentação.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
        }
    }
    private func fact(_ on: Bool, _ text: String) -> some View {
        HStack(spacing: 10) { Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? CompanionStyle.accent : CompanionStyle.muted).accessibilityHidden(true); Text(verbatim: text).font(.system(size: 14)) }
    }
}

/// De onde a equipe lê além da IA. Só a agenda se liga por aqui; o resto diz onde fica.
private struct OnboardingSources: View {
    @ObservedObject var calendar: CalendarViewModel
    let en: Bool
    var body: some View {
        let on = calendar.accessState == .fullAccess
        HStack(spacing: 14) {
            AgentRingAvatar(persona: .gantt, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(en ? "Mac calendar" : "Agenda do Mac").font(.system(size: 14))
                Text(en ? "so Gantt knows your day. GitHub and statements: on Ada's and Elinor's pages." : "para o Gantt saber do seu dia. GitHub e extratos ficam nas páginas da Ada e da Elinor.").font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
            }
            Spacer(minLength: 8)
            if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(CompanionStyle.accent).accessibilityLabel(en ? "Connected" : "Conectada") }
            else { Button(en ? "Connect" : "Conectar") { calendar.requestAccessAndRefresh() }.buttonStyle(IslandActionStyle(height: 32)).disabled(calendar.isRequestingAccess) }
        }.padding(.horizontal, 16)
    }
}
