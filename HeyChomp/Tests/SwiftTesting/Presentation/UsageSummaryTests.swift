import Foundation
import Testing

extension LogicTests {
    @Suite @MainActor struct UsageSummaryTests {
        private func point(_ id: Int, _ provider: AIProvider, _ date: Date) -> AIUsagePoint {
            AIUsagePoint(id: "\(id)", provider: provider, date: date, model: "m\(id % 5)", project: "p", input: 10, output: 5, cached: 0)
        }

        @Test("G38.01 o resumo do Uso de IA soma por dia e por provedor e ignora o que é de antes")
        func totals() throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "America/Recife"))
            let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24)))
            let points = [
                point(1, .codex, today.addingTimeInterval(3600)), point(2, .claude, today.addingTimeInterval(-60)),
                point(3, .claude, today.addingTimeInterval(-6 * 86400)), point(4, .codex, today.addingTimeInterval(-6 * 86400 - 1)),
            ]
            let summary = UsagePeriodSummary(points: points, days: 7, today: today, calendar: calendar) { points, _ in
                var value = TokenEstimate()
                value.usd = Decimal(points.count); value.pricedTokens = 1
                return value
            }
            #expect(summary.total == 45)
            #expect(summary.byDay.map(\.1) == [15, 0, 0, 0, 0, 15, 15])
            #expect(summary.byProvider.map(\.1) == [15, 30, 0])
            #expect(summary.costUSD == 3)
            #expect(summary.costByDay == [1, 0, 0, 0, 0, 1, 1])
        }

        @Test("O iPhone recebe os mesmos totais da página do Mac, por período e por IA, sem refazer a conta")
        func panes() throws {
            let now = Date.now, today = Calendar.current.startOfDay(for: now)
            // Um histórico pesado: 60 mil registros em 60 dias.
            let ai = AIUsageViewModel(defaults: UserDefaults(suiteName: FileManager.default.temporaryDirectory.path + "/HeyChompTests-\(UUID().uuidString)")!,
                                      initialAnalytics: AIAnalytics(points: (0..<60_000).map { point($0, $0 % 3 == 0 ? .codex : .claude, today.addingTimeInterval(Double(-$0) * 86.4 + 1)) }))
            let clock = ContinuousClock.now
            let panes = MacUsage.panes(ai, at: now)
            let first = ContinuousClock.now - clock
            print("REAL painéis: \(first)")
            #expect(panes.count == 12 && first < .seconds(4))
            let week = try #require(panes.first { $0.days == 7 && $0.provider == nil })
            let page = UsagePeriodSummary(points: ai.analytics.points, days: 7, today: today) { ai.estimate($0, provider: $1) }
            #expect(week.tokens == page.total && week.bars == page.byDay.map(\.1) && week.bars.count == 7)
            #expect(week.shares.map(\.tokens).reduce(0, +) == week.tokens)
            #expect(panes.filter { $0.days == 7 && $0.provider != nil }.map(\.tokens).reduce(0, +) == week.tokens)
            #expect(panes.first { $0.days == 1 && $0.provider == nil }?.bars.count == 24)
            let again = ContinuousClock.now
            #expect(MacUsage.panes(ai, at: now) == panes && ContinuousClock.now - again < .milliseconds(50))
        }

        @Test("G38.02 a tela reaproveita as contas até os dados mudarem")
        func memo() {
            let memo = UsageMemo()
            var runs = 0
            for _ in 0..<100 { _ = memo.value("total", 1) { runs += 1; return runs } }
            #expect(runs == 1)
            #expect(memo.value("total", 2) { runs += 1; return runs } == 2)
            let usage = AIUsageViewModel(defaults: UserDefaults(suiteName: FileManager.default.temporaryDirectory.path + "/HeyChompTests-\(UUID().uuidString)")!)
            let before = usage.dataRevision
            usage.useAutomaticPrices(.codex)
            #expect(usage.dataRevision > before)
        }

        @Test("G38.05 a checagem rápida acha quem está trabalhando sem reler sessões paradas")
        func currentWork() async throws {
            let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let folder = home.appendingPathComponent(".codex/sessions/2026/12/24")
            defer { try? FileManager.default.removeItem(at: home) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let now = Date(), stamp = now.addingTimeInterval(-30).formatted(.iso8601)
            let line = #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"task_started","turn_id":"t"}}"# + "\n"
            let active = folder.appendingPathComponent("rollout-a.jsonl"), old = folder.appendingPathComponent("rollout-b.jsonl")
            try line.write(to: active, atomically: true, encoding: .utf8)
            try line.write(to: old, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-900)], ofItemAtPath: old.path)
            let work = await AIAnalyticsReader(home: home, codexHome: nil).readWork(providers: [.codex], now: now)
            #expect(work.count == 1)
        }

        @Test("G38.06 rede sem contador de recebidos aparece como indisponível, não como zero")
        func networkUnknown() {
            var counters = SystemCounters()
            #expect(!SystemPage.receivesUnknown(counters))
            counters.sent = 950_000_000
            #expect(SystemPage.receivesUnknown(counters))
            counters.received = 1
            #expect(!SystemPage.receivesUnknown(counters))
        }

        @Test("G38.07 classificação e horas somam só o período pedido, do maior para o menor")
        func rankingAndHours() {
            let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
            func point(_ id: String, _ hour: Double, _ project: String, _ tokens: Int64) -> AIUsagePoint {
                AIUsagePoint(id: id, provider: .codex, date: day.addingTimeInterval(hour * 3600), model: "m", project: project, input: tokens, output: 0, cached: 0)
            }
            let points = [point("a", 1, "um", 5), point("b", 1.5, "dois", 9), point("c", 3, "um", 6), point("d", -2, "velho", 100)]
            let rows = UsagePeriodSummary.ranking(points, since: day) { $0.project }
            #expect(rows.map(\.0) == ["um", "dois"] && rows.map(\.1) == [11, 9])
            let hours = UsagePeriodSummary.byHour(points, today: day)
            #expect(hours.count == 24 && hours[1].1 == 14 && hours[3].1 == 6 && hours.reduce(0) { $0 + $1.1 } == 20)
        }

        @Test("G38.08 Agenda junta o mesmo compromisso de duas contas e mostra só o dia escolhido")
        func agendaDay() {
            let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
            func event(_ id: String, _ title: String, _ hour: Double, _ account: String, allDay: Bool = false) -> CalendarEventSummary {
                CalendarEventSummary(id: id, title: title, startDate: day.addingTimeInterval(hour * 3600), endDate: day.addingTimeInterval(hour * 3600 + 3600), calendarID: account, calendarTitle: account, isAllDay: allDay, url: nil)
            }
            let all = [event("1", "Aula", 8, "casa"), event("2", "Aula", 8, "escola"), event("3", "Prova", 0, "casa", allDay: true), event("4", "Outro dia", 30, "casa"), event("5", "Aula", 10, "casa")]
            let result = AgendaPage.events(on: day, in: all)
            #expect(result.map(\.id) == ["3", "1", "5"])
            #expect(result[1].calendarTitle == "casa · escola")
        }

        @Test("G38.03 o menu de ferramentas fica com o que o dono escolheu; o resto some do menu e da busca")
        func tools() {
            #expect(AppSection.tools == [.aiLimits, .calendar, .focus, .system, .audio])
            #expect(AppSection.reachable.allSatisfy { !AppSection.parked.contains($0) })
            #expect(Set(AppSection.tools).isSubset(of: Set(AppSection.reachable)))
        }

        @Test("G38.04 as datas das sessões continuam lidas nos formatos conhecidos")
        func dates() {
            let expected = Date(timeIntervalSince1970: 1_798_113_600)
            for text in ["2026-12-24T12:00:00Z", "2026-12-24T12:00:00.000Z", "2026-12-24T09:00:00-03:00", "2026-12-24T12:00:00.000000Z"] {
                #expect(AIActivityParser.parseDate(text) == expected, "\(text)")
            }
            #expect(AIActivityParser.parseDate("ontem") == nil)
        }
    }
}
