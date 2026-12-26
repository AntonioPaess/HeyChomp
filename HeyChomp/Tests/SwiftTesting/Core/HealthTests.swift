import Foundation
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

        @Test("Hoje · zerado vira linha, e saúde sem dado não aparece em lugar nenhum") func blocks() {
            let some: [TodayBlock: Bool] = [.next: true, .health: false, .focus: false, .delivered: true]
            #expect(TodayNumbers.shown(some) == [.next, .delivered])
            #expect(TodayNumbers.quiet(some) == [.focus])
            #expect(TodayNumbers.shown([:]).isEmpty && !TodayNumbers.quiet([:]).contains(.health))
            #expect(TodayNumbers.shown([.health: true]) == [.health])
        }

        @Test("Hoje · ao lado do próximo vêm o dia todo e o que falta do mesmo dia") func sameDay() {
            let next = event("reunião", 26, 14)
            let list = [event("cedo", 26, 9), event("feriado", 26, 0, whole: true), next, event("jantar", 26, 20), event("dentista", 26, 16), event("outro dia", 27, 10)]
            #expect(TodayNumbers.alsoOn(next, in: list, calendar: calendar).map(\.id) == ["feriado", "dentista", "jantar"])
        }
    }
}
