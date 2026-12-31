import CoreImage
import Foundation
import SwiftUI
import Testing

extension LogicTests {
    @MainActor @Suite(.tags(.interactions)) struct HealthTests {
        private let now = Date(timeIntervalSince1970: 1_797_000_000)
        private func file() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("health-\(UUID().uuidString)/Health/health.json") }
        private func clean(_ url: URL) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }

        @Test("Saúde no Mac · vazia até chegar algo; guarda, relê e só o usuário abre o arquivo")
        func keeps() throws {
            let url = file(); defer { clean(url) }
            let model = HealthViewModel(url: url)
            #expect(model.snapshot == nil)
            let sent = HealthFixture.snapshot(now: now)
            #expect(model.receive(sent) == .saved)
            #expect(HealthViewModel(url: url).snapshot == sent)
            #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
        }

        @Test("Hora de levantar · andar com o iPhone ligado zera a conta e tira o aviso da tela")
        func treadmill() throws {
            let name = "nudge-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
            let nudges = RitaStandNudges(defaults: defaults)
            var moved: Date?
            nudges.idleSeconds = { 0 }; nudges.movedAt = { moved }; nudges.thresholdMinutes = 25
            nudges.evaluate(now: now)
            nudges.evaluate(now: now.addingTimeInterval(1600))
            #expect(nudges.nudge?.minutes == 26)
            moved = now.addingTimeInterval(1650)
            nudges.evaluate(now: now.addingTimeInterval(1700))
            #expect(nudges.nudge == nil)
            // Parou de andar às 1650: só avisa 25 minutos depois disso.
            nudges.evaluate(now: now.addingTimeInterval(2400))
            nudges.evaluate(now: now.addingTimeInterval(3100))
            #expect(nudges.nudge == nil)
            nudges.evaluate(now: now.addingTimeInterval(3950))
            #expect(nudges.nudge != nil)
        }

        @Test("Tabela da resposta · vira linhas e colunas, e o resto segue texto")
        func table() throws {
            let text = "Hoje:\n| Atividade | Duração | Gasto |\n|---|:---:|---|\n| Força (13:43) | 47 min | 361 kcal |\n| Corrida | 30 min | **225 kcal** |\n\nFim | sem tabela"
            let pieces = ReplyTable.split(text)
            guard pieces.count == 3, case .table(let table) = pieces[1] else { Issue.record("\(pieces)"); return }
            #expect(pieces[0] == .text("Hoje:") && pieces[2] == .text("Fim | sem tabela"))
            #expect(table.header == ["Atividade", "Duração", "Gasto"] && table.rows.count == 2 && table.rows[0][2] == "361 kcal")
            #expect(!table.isNumeric(0) && table.isNumeric(1) && table.isNumeric(2))
            let blocks = AgentMarkdown.parse(text)
            #expect(blocks.count == 3); if case .table = blocks[1] {} else { Issue.record("Sem tabela no Mac") }
            #expect(ReplyTable.split("```\n| a | b |\n|---|---|\n```").count == 1)
            let renderer = ImageRenderer(content: AgentMarkdownView(markdown: text).frame(width: 420).padding(20).background(.black).environment(\.colorScheme, .dark)); renderer.scale = 2
            let picture = CIImage(cgImage: try #require(renderer.cgImage))
            try? CIContext().writePNGRepresentation(of: picture, to: FileManager.default.temporaryDirectory.appendingPathComponent("tabela.png"), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }

        @Test("A Rita só recebe a saúde com permissão, e apagar os dados tira as duas coisas")
        func permission() throws {
            let url = file(); defer { clean(url) }
            let model = HealthViewModel(url: url)
            #expect(model.brief(now: now).contains("no data"))
            model.receive(HealthFixture.snapshot(now: now))
            #expect(!model.teamUses && model.brief(now: now).contains("not allowed") && !model.brief(now: now).contains("Last workout"))
            model.letTeamUse(true)
            #expect(HealthViewModel(url: url).teamUses && model.brief(now: now).contains("Last workout"))
            // Uma leitura nova do iPhone não desfaz a permissão.
            var later = HealthFixture.snapshot(now: now); later.readAt = later.readAt.addingTimeInterval(60)
            #expect(model.receive(later) == .saved && model.teamUses)
            model.erase()
            model.receive(HealthFixture.snapshot(now: now))
            #expect(!model.teamUses && !HealthViewModel(url: url).teamUses)
        }

        /// Desenhada, encolhida, torta e desfocada, como a câmera vê.
        @Test("Ligação com o iPhone · a bola de pontos é lida em qualquer momento da animação", arguments: [0.0, 0.7, 1.9])
        func ball(_ time: Double) throws {
            let reader = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
            for name in ["Mac", "MacBook Pro de Fulano de Tal da Silva"] {
                let code = try #require(LinkPairing.make(mac: name)).code, dots = try #require(LinkDots(code))
                let view = Canvas { g, size in LinkBall.draw(g, size, dots, time) }.overlay { AgentPortrait(persona: .sig, size: 48) }.frame(width: 330, height: 330).padding(30).background(.black)
                let renderer = ImageRenderer(content: view); renderer.scale = 2
                let picture = CIImage(cgImage: try #require(renderer.cgImage))
                let looks = [picture, picture.transformed(by: .init(scaleX: 0.55, y: 0.55)), picture.transformed(by: .init(rotationAngle: 0.3)), picture.applyingGaussianBlur(sigma: 2).cropped(to: picture.extent)]
                for (index, look) in looks.enumerated() {
                    #expect((reader.features(in: look).first as? CIQRCodeFeature)?.messageString == code, "\(name), visão \(index)")
                }
                if time == 0, name == "Mac" { try? CIContext().writePNGRepresentation(of: picture, to: FileManager.default.temporaryDirectory.appendingPathComponent("bola.png"), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) }
            }
        }

        @Test("Ligação com o iPhone · todo código mostrado liga", .timeLimit(.minutes(1)))
        func pairs() async throws {
            for round in 0..<8 {
                let url = file(), name = "link-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name)); defer { clean(url); defaults.removePersistentDomain(forName: name) }
                let mac = PhoneLinkViewModel(health: HealthViewModel(url: url), defaults: defaults, saveKey: { _ in true }, clearKey: {})
                mac.showCode()
                let pairing = try #require(mac.code.flatMap(LinkPairing.init(code:)))
                var reply: LinkReply?
                for _ in 0..<4 where reply == nil { reply = try? await DeviceLink.ask(LinkRequest(device: "iPhone"), pairing: pairing, timeout: .seconds(5)) }
                #expect(reply != nil && mac.phase == .on && mac.code == nil, "rodada \(round)")
                mac.unlink()
            }
        }

        @Test("Uso para o iPhone · mesmas contas do Mac, por projeto, bot e modelo, sem a resposta")
        func usage() throws {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("uso-\(UUID())"); defer { try? FileManager.default.removeItem(at: folder) }
            let name = "uso-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
            let projects = ProjectsViewModel(url: folder.appendingPathComponent("projects.json"))
            var project = Project(name: "Site", bots: [ProjectBot(id: "dev", name: "Dev")]); project.monthlyLimit = 100
            project.runs = [BotRun(date: .now, bot: "dev", request: "Faça o login", answer: "resposta que não viaja", seconds: 1, uses: [.init(provider: .claudeCode, model: "claude-haiku-5-5", tokens: 10, usd: 5, brl: 25)]),
                            BotRun(date: .now, bot: "sumiu", request: "Outro", answer: "", seconds: 1, uses: [.init(provider: .claudeCode, model: "claude-haiku-5-5", tokens: 10, usd: 5, brl: 25)])]
            projects.save(project)
            let usage = MacUsage.now(projects: projects, ai: AIUsageViewModel(defaults: defaults, readClaude: { nil }, read: { _ in nil }), codex: CodexUsageViewModel(defaults: defaults, load: { throw CancellationError() }))
            let group = try #require(usage.groups.first)
            #expect(usage.groups.count == 1 && group.name == "Site" && group.answers == 2 && group.limitPart == 0.5 && group.part == 1)
            #expect(usage.total == UsageText.money(50) && group.value == usage.total)
            #expect(Set(group.bots.map(\.name)) == ["Dev", tr("Bot apagado", "Deleted bot")] && group.bots.allSatisfy { $0.part == 0.5 })
            #expect(group.models.count == 1 && group.jobs.first?.title == "Faça o login")
            let sent = try #require(String(data: JSONEncoder().encode(usage), encoding: .utf8))
            #expect(!sent.contains("não viaja") && usage.limits.isEmpty)
        }

        /// O caminho inteiro na rede desta máquina: código na tela, iPhone lê, uso volta, saúde fica, desligar apaga.
        @Test("Ligação com o iPhone · do código ao desligar", .timeLimit(.minutes(1)))
        func link() async throws {
            let url = file(); defer { clean(url) }
            let name = "link-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
            let health = HealthViewModel(url: url); var saved: LinkPairing?
            let mac = PhoneLinkViewModel(health: health, defaults: defaults, saveKey: { saved = $0; return true }, clearKey: { saved = nil })
            mac.usage = { MacUsage(updatedAt: self.now, month: self.now, total: "R$ 12,00", answers: 3, groups: [], limits: []) }
            mac.showCode()
            let pairing = try #require(mac.code.flatMap(LinkPairing.init(code:)))
            // O código aparece antes de a rede local anunciar: como a pessoa, tenta de novo.
            var first: LinkReply?
            for _ in 0..<4 where first == nil { first = try? await DeviceLink.ask(LinkRequest(device: "iPhone de teste"), pairing: pairing, timeout: .seconds(5)) }
            #expect(first?.usage?.total == "R$ 12,00")
            #expect(mac.phase == .on && mac.code == nil && mac.phone == "iPhone de teste")
            // O código leva só o começo do nome do Mac; o que identifica o par é o nome sorteado e a chave.
            #expect(saved?.id == pairing.id && saved?.key == pairing.key)

            let sent = HealthFixture.snapshot(now: now)
            #expect(try await DeviceLink.ask(LinkRequest(device: "iPhone de teste", health: sent), pairing: pairing).tookHealth)
            #expect(health.snapshot == sent)
            // Mostrar outro código e desistir não derruba o iPhone de antes.
            mac.showCode(); mac.hideCode()
            #expect(mac.phase == .on)
            #expect(try await DeviceLink.ask(LinkRequest(device: "iPhone de teste"), pairing: pairing).tookHealth == false)
            #expect(health.snapshot == sent)

            mac.unlink()
            #expect(mac.phase == .off && saved == nil && health.snapshot == nil && mac.phone.isEmpty)
            await #expect(throws: LinkError.self) { _ = try await DeviceLink.ask(LinkRequest(device: "iPhone de teste"), pairing: pairing, timeout: .seconds(3)) }
        }

        @Test("Saúde no Mac · quadro atrasado não apaga o novo, e formato de um app mais novo é recusado")
        func order() {
            let url = file(); defer { clean(url) }
            let model = HealthViewModel(url: url), sent = HealthFixture.snapshot(now: now)
            model.receive(sent)
            #expect(model.receive(HealthFixture.snapshot(now: now, readAt: now - 3600)) == .older)
            var future = HealthFixture.snapshot(now: now, readAt: now + 60); future.version = HealthSnapshot.currentVersion + 1
            #expect(model.receive(future) == .unsupported)
            #expect(model.snapshot == sent)
        }

        @Test("Saúde no Mac · desligar a leitura no iPhone limpa o Mac, e apagar tira o arquivo")
        func erases() {
            let url = file(); defer { clean(url) }
            let model = HealthViewModel(url: url)
            model.receive(HealthFixture.snapshot(now: now))
            #expect(model.receive(HealthSnapshot(device: "iPhone", readAt: now + 60, timeZone: "America/Recife", sleepGoal: 480, stepGoal: 8000)) == .saved)
            #expect(model.snapshot == nil && !FileManager.default.fileExists(atPath: url.path))
            model.receive(HealthFixture.snapshot(now: now + 120))
            #expect(model.erase() && model.snapshot == nil && HealthViewModel(url: url).snapshot == nil)
        }

        @Test("Saúde · arquivo estragado não derruba nada, e treino desconhecido vira Treino")
        func tolerant() throws {
            let url = file(); defer { clean(url) }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("broken".utf8).write(to: url)
            #expect(HealthViewModel(url: url).snapshot == nil)
            #expect(try JSONDecoder().decode([HealthActivity].self, from: Data(#"["running","kite"]"#.utf8)) == [.running, .other])
        }

        @Test("Saúde · o cartão cai para a medida que existe e não passa dado velho por atual")
        func brief() {
            let full = HealthBrief(HealthFixture.snapshot(now: now), now: now, en: false)
            #expect(Int(full.value) != nil && full.detail == "prontidão · dormiu 7h12" && !full.quiet)
            let short = HealthBrief(HealthFixture.snapshot(now: now, days: 3), now: now, en: false)
            #expect(short.value == "7h12" && short.detail.hasPrefix("de sono · "))
            #expect(HealthBrief(HealthFixture.snapshot(now: now, sleep: nil, days: 3), now: now, en: true).detail == "steps today")
            let old = HealthBrief(HealthFixture.snapshot(now: now, readAt: now - 3 * 86_400), now: now, en: false)
            #expect(old == HealthBrief(HealthFixture.snapshot(now: now, readAt: now - 3 * 86_400), now: now, en: false))
            #expect(old.value == "Sem leitura hoje" && old.detail == "lido há 3 dias" && old.quiet)
        }

        @Test("Saúde · o dia é o do iPhone, mesmo com o Mac em outro fuso")
        func zones() {
            // 22h30 em Recife: em Tóquio já é o dia seguinte.
            var recife = Calendar(identifier: .gregorian); recife.timeZone = TimeZone(identifier: "America/Recife")!
            let night = recife.date(bySettingHour: 22, minute: 30, second: 0, of: now)!
            let sent = HealthFixture.snapshot(now: night, zone: "America/Recife")
            #expect(sent.insights(now: night).today?.sleepMinutes == 432)
            #expect(sent.insights(now: night).lastDays(7).allSatisfy { $0 != nil })
            // Leitura parada há dez dias não vira a média "desta semana".
            #expect(sent.insights(now: night).week(\.restingHeart) != nil && sent.insights(now: night + 10 * 86_400).week(\.restingHeart) == nil)
            #expect(sent.insights(now: night + 3 * 86_400).lastDays(7).suffix(3).allSatisfy { $0 == nil })
        }
    }

    @Suite(.tags(.interactions)) struct TodayBlocksTests {
        private let calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Recife")!; return c }()
        private func event(_ id: String, _ day: Int, _ hour: Int, whole: Bool = false) -> CalendarEventSummary {
            let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
            return CalendarEventSummary(id: id, title: id, startDate: start, endDate: start.addingTimeInterval(whole ? 86_399 : 3600), calendarID: "c", calendarTitle: "c", isAllDay: whole, url: nil)
        }

        @Test("Hoje · seu dia tem o dia todo e o que ainda não acabou") func leftOfToday() {
            let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 14, minute: 30))!
            let list = [event("cedo", 26, 9), event("jantar", 26, 20), event("reunião", 26, 14), event("feriado", 26, 0, whole: true), event("outro dia", 27, 10)]
            #expect(TodayNumbers.today(list, now: now, calendar: calendar).map(\.id) == ["feriado", "reunião", "jantar"])
        }

        @Test("Rita · o sinal de hoje cai na faixa de sempre da pessoa, e sem histórico fica só o número") func signals() throws {
            let now = Date(), snapshot = HealthFixture.snapshot(now: now), all = HealthSignal.all(snapshot, now: now, en: false)
            #expect(all.map(\.id) == ["rest", "vfc"] && all.allSatisfy { $0.isUsual != nil })
            var odd = snapshot; odd.days[odd.days.count - 1].restingHeart = 90
            #expect(HealthSignal.all(odd, now: now, en: false).first?.isUsual == false)
            let short = HealthSignal.all(HealthFixture.snapshot(now: now, days: 3), now: now, en: false)
            #expect(short.count == 2 && short.allSatisfy { $0.place == nil })
        }

        @Test("Rita · o calendário acende só os dias treinados do mês, na semana do país") func trainingMonth() throws {
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo")); calendar.firstWeekday = 1
            func day(_ month: Int, _ day: Int, _ hour: Int = 18) throws -> Date { try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))) }
            func workout(_ start: Date, _ calories: Int?) -> HealthWorkout { HealthWorkout(id: UUID(), activity: .strength, start: start, minutes: 45, calories: calories, source: "Hevy") }
            let all = [workout(try day(12, 3), 200), workout(try day(12, 3, 7), nil), workout(try day(12, 26), 100), workout(try day(11, 30), 900)]
            let month = TrainingMonth(all, month: try day(12, 27), calendar: calendar)
            // Dezembro de 2026 começa numa terça: domingo e segunda ficam vazios.
            #expect(month.blanks == 2 && month.days.count == 31 && month.count == 3 && month.minutes == 135 && month.calories == 300)
            #expect(month.workouts.keys.map { calendar.component(.day, from: $0) }.sorted() == [3, 26])
            calendar.firstWeekday = 2
            let empty = TrainingMonth([], month: try day(12, 27), calendar: calendar)
            #expect(empty.blanks == 1 && empty.calories == nil)
        }
    }
}
