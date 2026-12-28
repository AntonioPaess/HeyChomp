import AppKit
import Foundation
import Testing

extension MacContractsTests {
    @MainActor @Suite(.tags(.isolated, .interactions)) struct IslandFormsTests {
        private func make() throws -> (f: PresentationFixture, center: EnginePermissionCenter) {
            let center = EnginePermissionCenter()
            return (try PresentationFixture(permissions: center, createActivation: false), center)
        }
        private func request(_ key: String, summary: String = "Enviar a pauta", target: String = "time@exemplo.com", detail: String? = nil) -> ActionRequest {
            ActionRequest(agent: AgentRef(role: .gantt, id: "gantt", project: nil), tool: "mail", kind: .send, target: target, summary: summary,
                          idempotencyKey: key, userInitiated: true, background: false, requestedAt: .now, detail: detail)
        }

        @Test("Widget · cada página tem a forma do lugar: gaveta na lateral, coluna no cartão solto, larga no notch") func pagesFollowThePlace() throws {
            let (f, _) = try make(), notch = f.notch; defer { f.cleanup() }
            let pages: [() -> Void] = [notch.showAILimits, notch.showTimer, notch.showKeepAwake, notch.showCalendar, notch.showCapture, notch.showClipboard,
                                       notch.showSystem, notch.showDisplayPower, notch.showAudio, notch.showAvatars, notch.showAgentRoom, notch.showTools]
            func widths(_ place: CompanionPlacement) -> Set<CGFloat> { f.preferences.savedPlacement = place; return Set(pages.map { open in open(); return notch.geometry.width }) }
            #expect(widths(.side) == [IslandMetrics.sideWidth])
            notch.showAILimits(); #expect(notch.geometry.height > notch.geometry.width * 1.5)
            for place in [CompanionPlacement.bubble, .cursor, .menuBar] { #expect(widths(place) == [IslandMetrics.panelWidth]) }
            #expect(widths(.notch).allSatisfy { $0 >= 480 })
        }
        @Test("Widget · os cartões empilham quando o lugar é estreito e ficam como estavam na janela") func pageFit() {
            #expect(!PageFit.window.widget && !PageFit.window.column && !PageFit.window.slim)
            #expect(PageFit(width: 328).slim && PageFit(width: 328).column)
            #expect(PageFit(width: 448).column && !PageFit(width: 448).slim)
            #expect(PageFit(width: 568).widget && !PageFit(width: 568).column)
        }
        @Test("Ilha · sem nada acontecendo repousa; trabalho, pedido e resposta trocam a forma") func forms() async throws {
            let (f, center) = try make(), notch = f.notch; defer { f.cleanup() }
            #expect(notch.islandForm == .rest && notch.homeForm == .panel && !notch.hasIslandActivity)
            let journal = notch.spatialAssistant.taskJournal
            let id = journal.begin(kind: .workflow, request: "Proposta", language: "pt-BR")
            journal.update(id, workflow: [.init(persona: .ada, request: "revisar", result: "ok"), .init(persona: .toni, request: "resumir")])
            notch.updateSnapshot(); notch.showIsland()
            #expect(notch.islandForm == .working && notch.presentation == .island && notch.geometry.width == IslandMetrics.workingWidth)
            let work = try #require(notch.snapshot.works.first)
            #expect(work.persona == .toni && work.progress == 0.5)

            let answer = Task { await center.ask(request("a")) }
            while center.pending.isEmpty { await Task.yield() }
            notch.updateSnapshot()
            #expect(notch.islandForm == .approval)
            notch.clickIsland(); #expect(notch.presentation == .home && notch.activeTab == .now)
            notch.answer(try #require(notch.snapshot.approvals.first), allow: false)
            let result = await answer.value
            #expect(!result.allow && !result.always && notch.snapshot.approvals.isEmpty)
        }

        @Test("Pedido · o título diz a coisa exata quando a ferramenta é conhecida e quantas linhas faltam ler") func headline() {
            func title(_ tool: String, _ kind: ActionKind) -> String {
                EnginePermissionCard.headline(ActionRequest(agent: AgentRef(role: .gantt, id: "gantt", project: nil), tool: tool, kind: kind, target: "", summary: "",
                                                            idempotencyKey: tool, userInitiated: true, background: false, requestedAt: .now), english: false)
            }
            #expect(title("mail", .send) == "Gantt quer enviar um e-mail")
            #expect(title("delete_event", .delete) == "Gantt quer apagar um evento")
            #expect(title("update_event", .send) == "Gantt quer mudar um evento e avisar os convidados")
            #expect(title("ferramenta_nova", .send) == "Gantt quer enviar algo")
            #expect(EnginePermissionCard.linesLeft(bottom: 0) == 0 && EnginePermissionCard.linesLeft(bottom: 400) > 0)
        }

        @Test("Ilha · quem termina aparece uma vez, sem inventar etapas para trabalho sem etapas") func finish() throws {
            let (f, _) = try make(), notch = f.notch; defer { f.cleanup() }
            notch.surfacesActivity = true
            let journal = notch.spatialAssistant.taskJournal
            let id = journal.begin(kind: .research, request: "Comparar planos", language: "pt-BR")
            notch.updateSnapshot()
            #expect(notch.snapshot.works.first?.progress == nil)
            journal.update(id, state: .completed, result: "ok"); notch.updateSnapshot()
            #expect(notch.islandForm == .finished && notch.snapshot.finish?.text == "Comparar planos")
            notch.clearFinish(); notch.updateSnapshot()
            #expect(notch.snapshot.finish == nil && notch.islandForm == .rest)
        }

        @Test("Aprovação · destino sempre aparece e texto cortado ou longo exige ler o cartão") func approvals() {
            let short = IslandApproval.engine(request("a"))
            #expect(short.detail(false) == "Enviar a pauta · time@exemplo.com" && !short.needsReading && short.fits(34))
            #expect(IslandApproval.engine(request("b", detail: "texto completo")).needsReading)
            #expect(IslandApproval.engine(request("c", summary: String(repeating: "x", count: 140))).needsReading)
            #expect(IslandApproval.engine(request("d", summary: "uma linha\noutra linha")).needsReading)
            let system = IslandApproval.system(PendingSystemConfirmation(title: "Esvaziar", detail: "Apaga 3 itens", commandKey: "k"))
            #expect(system.detail(false) == "Apaga 3 itens")
        }

        @Test("Trabalho · uma linha por pessoa; o terminal aberto pelo próprio pedido não conta de novo") func onePerPerson() {
            let asked = Date(timeIntervalSince1970: 1_800_000_000)
            func work(_ id: String, _ persona: LocalChatPersona, _ source: IslandWork.Source, _ after: TimeInterval) -> IslandWork {
                IslandWork(id: id, persona: persona, detail: id, startedAt: asked.addingTimeInterval(after), source: source)
            }
            let same = IslandSnapshot.onePerPerson([work("revisar", .ada, .chat("1"), 0), work("codex", .ada, .cli, 3)])
            #expect(same.count == 1 && same[0].line(false) == "revisar")
            let other = IslandSnapshot.onePerPerson([work("revisar", .ada, .chat("1"), 0), work("codex", .ada, .cli, -600), work("resumo", .toni, .task(UUID()), 0)])
            #expect(other.map(\.persona) == [.ada, .toni] && other[0].line(false) == "revisar e mais 1" && other[0].line(true) == "revisar and 1 more")
        }

        @Test("Aprovações · a altura acompanha o pedido aberto e nunca mostra o nome interno") func openApproval() {
            let short = IslandApproval.engine(request("a")), long = IslandApproval.engine(request("b", detail: "texto completo"))
            let both = IslandSnapshot(approvals: [short, long])
            #expect(IslandMetrics.approvals(both, open: "b") > IslandMetrics.approvals(both) && IslandMetrics.approvals(IslandSnapshot()) == 0)
            #expect(IslandMetrics.approvals(both) > IslandMetrics.approvals(IslandSnapshot(approvals: [short])))
            #expect(EnginePermissionCard.place(request("a"), english: false) == "por e-mail · time@exemplo.com")
            let shell = ActionRequest(agent: AgentRef(role: .ada, id: "ada", project: nil), tool: "add_reminder", kind: .write, target: "add_reminder", summary: "", idempotencyKey: "s", userInitiated: true, background: false, requestedAt: .now, detail: nil)
            #expect(IslandApproval.engine(shell).detail(false) == "lembretes")
        }

        @Test("Atalhos · no máximo quatro, sem recurso congelado, e tirar um não traz outro") func shortcuts() throws {
            let (f, _) = try make(), preferences = f.preferences; defer { f.cleanup() }
            #expect(preferences.visibleRail == [.timer, .preferences, .audio, .ai])
            preferences.editRail(.none, at: preferences.railSlots[1])
            #expect(preferences.visibleRail == [.timer, .audio, .ai] && preferences.railSlots.count == 4)
            let free = try #require(preferences.railSlots.first { preferences.railActions[$0] == .none })
            preferences.editRail(.calendar, at: free)
            #expect(preferences.visibleRail.count == 4 && preferences.visibleRail.contains(.calendar))
            // Quem tinha "Todas as ferramentas" salvo não ganha um buraco: o atalho seguinte aparece.
            preferences.setRail(.tools, at: 0)
            #expect(!preferences.visibleRail.contains(.tools) && !preferences.visibleRail.isEmpty)
        }

        @Test("Ilha · cobre a barra de menus inteira e só usa medidas inteiras") func strip() {
            #expect(NotchGeometry.strip(camera: 32, menuBar: 33) == 33)
            // Barra escondida, ou área reservada por outro motivo: vale a câmera.
            #expect(NotchGeometry.strip(camera: 32, menuBar: 0) == 32 && NotchGeometry.strip(camera: 32, menuBar: 80) == 32)
            let small = NotchGeometry(width: 459, cutoutWidth: 185, cutoutHeight: 33, bodyHeight: 198.4 * 0.85).snapped
            #expect(small.height == small.height.rounded() && small.width.truncatingRemainder(dividingBy: 2) == 0 && small.height >= 39 + 198.4 * 0.85)
        }

        @Test("Junto do cursor · trocar de página não tira o painel do lugar") func heldPanel() {
            let area = CGRect(x: 0, y: 80, width: 1728, height: 1004), cursor = CGRect(x: 1200, y: 560, width: 36, height: 36)
            let home = FloatingPlacement.frame(size: CGSize(width: 408, height: 300), placement: .cursor, area: area, anchor: cursor)
            let top = CGPoint(x: home.minX, y: home.maxY), room = FloatingPlacement.room(under: top, area: area)
            let page = FloatingPlacement.held(top: top, size: CGSize(width: 408, height: min(510, room)), area: area)
            #expect(page.maxY == home.maxY && page.minX == home.minX && area.contains(page) && page.height > home.height)
            // Sem espaço embaixo, sobe só o que falta, e nunca sai da tela.
            let low = FloatingPlacement.held(top: CGPoint(x: 1600, y: 300), size: CGSize(width: 408, height: 360), area: area)
            #expect(area.contains(low) && low.minY == area.minY + 8)
        }

        @Test("Bolha · gruda no ponto mais perto e o painel nunca sai da tela", arguments: BubbleSpot.allCases) func bubble(_ spot: BubbleSpot) {
            let area = CGRect(x: -1200, y: 40, width: 1200, height: 760)
            let origin = spot.origin(in: area), bubble = CGRect(origin: origin, size: CGSize(width: BubbleSpot.size, height: BubbleSpot.size))
            #expect(area.contains(bubble))
            #expect(BubbleSpot.nearest(to: CGPoint(x: origin.x + 9, y: origin.y - 7), in: area) == spot)
            for place in CompanionPlacement.allCases {
                let frame = FloatingPlacement.frame(size: CGSize(width: 480, height: 420), placement: place, area: area, anchor: bubble)
                #expect(area.contains(frame))
            }
        }

        @Test("Lugar · a escolha fica salva e muda as abas") func placement() throws {
            let (f, _) = try make(), notch = f.notch, preferences = f.preferences; defer { f.cleanup() }
            #expect(notch.placement == .notch && notch.homeTabs == [.now])
            preferences.savedPlacement = .side
            #expect(notch.homeTabs == [.now] && notch.activeTab == .now)
            for place in [CompanionPlacement.bubble, .cursor, .menuBar] {
                preferences.savedPlacement = place
                // Todo lugar abre mostrando o que acontece agora; a conversa fica ao lado.
                #expect(notch.homeTabs == [.now, .chat] && notch.activeTab == .now)
            }
            preferences.savedPlacement = .side
            #expect(CompanionPreferences(defaults: f.defaults).savedPlacement == .side)
        }

        @Test("Bolha · quem termina fica nela; falha e pedido viram cartão no alto à direita") func bubbleFinish() throws {
            let (f, _) = try make(), notch = f.notch; defer { f.cleanup() }
            let done = IslandFinish(id: "a", persona: .ada, text: "Pronto", conversationID: nil), failed = IslandFinish(id: "b", persona: .ada, text: "Falhou", conversationID: nil, failed: true)
            f.preferences.savedPlacement = .bubble
            #expect(notch.staysInBubble(done) && !notch.staysInBubble(failed))
            f.preferences.savedPlacement = .notch
            #expect(!notch.staysInBubble(done))
            #expect(Set(LocalChatPersona.allCases.map(BubbleArrival.gesture)).count == LocalChatPersona.allCases.count)
        }

        @Test("G33.137 trabalhando não ocupa o canto da tela; o pedido vai para lá e dá para fechar") func corner() async throws {
            let (f, center) = try make(), notch = f.notch; defer { f.cleanup() }
            f.preferences.savedPlacement = .bubble
            let journal = notch.spatialAssistant.taskJournal
            let id = journal.begin(kind: .workflow, request: "Proposta", language: "pt-BR")
            journal.update(id, workflow: [.init(persona: .ada, request: "revisar")])
            notch.updateSnapshot(); notch.showIsland()
            #expect(notch.islandForm == .working && !notch.cardOnScreen && notch.cardPlacement == .bubble)
            let answer = Task { await center.ask(request("c")) }
            while center.pending.isEmpty { await Task.yield() }
            notch.updateSnapshot()
            #expect(notch.isNotice && notch.cardOnScreen && notch.cardPlacement == .menuBar)
            notch.dismissNotice()
            #expect(!notch.isNotice && !notch.cardOnScreen && notch.snapshot.approvals.count == 1, "O pedido continua esperando")
            notch.answer(try #require(notch.snapshot.approvals.first), allow: false)
            _ = await answer.value
        }

        @Test("G33.103 Projetos aparecem na busca, e o painel cresce com a linha das abas") func hiddenProjects() {
            #expect(AppSection.reachable.contains(.projects))
            let quiet = IslandSnapshot()
            #expect(IslandMetrics.panel(quiet, tab: .now, quick: true, tabs: true) == IslandMetrics.panel(quiet, tab: .now, quick: true) + 40)
        }

        @Test("Onda · respeita o ritmo e volta ao silêncio") func meter() {
            let meter = VoiceLevelMeter()
            meter.push(decibels: -10, at: 1); meter.push(decibels: -10, at: 1.01); meter.push(decibels: .nan, at: 2)
            #expect(meter.levels.last == 1 && meter.levels.filter { $0 > 0 }.count == 1 && meter.levels.count == VoiceLevelMeter.count)
            meter.reset(); #expect(meter.levels.allSatisfy { $0 == 0 })
        }

        @Test("Ícone da barra · cada estado tem forma própria") func menuIcon() throws {
            #expect(MenuBarIconState(IslandSnapshot()) == .idle)
            #expect(MenuBarIconState(IslandSnapshot(listening: true)) == .listening)
            let sizes = try [MenuBarIconState.idle, .working, .listening].map { try #require(MenuBarIcon.image(.sig, $0)).size.width }
            #expect(Set(sizes).count == 3)
        }

        @Test("Hoje · conta só o que terminou, no dia em que terminou") func delivered() {
            let calendar = Calendar(identifier: .gregorian), now = Date(timeIntervalSince1970: 1_800_000_000)
            func task(_ state: CompanionTaskRecord.State, _ days: Int) -> CompanionTaskRecord {
                let date = calendar.date(byAdding: .day, value: -days, to: now)!
                return CompanionTaskRecord(id: UUID(), kind: .research, request: "r", language: "pt-BR", createdAt: date, updatedAt: date, state: state, progress: "", result: "")
            }
            let days = TodayNumbers.delivered([task(.completed, 0), task(.completed, 0), task(.running, 0), task(.completed, 2), task(.completed, 9)], now: now, calendar: calendar)
            #expect(days == [0, 0, 0, 0, 1, 0, 2])
            #expect(TodayNumbers.duration(50) == "50min" && TodayNumbers.duration(120) == "2h" && TodayNumbers.duration(125) == "2h05")
        }
    }
}

@Suite struct MotionTests {
    /// Uma página inteira precisa terminar de entrar em menos de meio segundo, até o último cartão.
    @Test func pagesArriveQuickly() {
        #expect(InterfaceMotion.arrivalDuration + 6 * InterfaceMotion.stagger < 0.5)
    }
    /// A página do Chomp abre com a última resposta do macOS, sem perguntar de novo ao desenhar.
    @MainActor @Test func accessIsRememberedAfterReading() async {
        let read = await GrantedAccess.read()
        #expect(GrantedAccess.last == read)
    }
}
