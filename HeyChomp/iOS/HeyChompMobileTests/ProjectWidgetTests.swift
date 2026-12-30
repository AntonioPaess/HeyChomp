import Foundation
import SwiftUI
import Testing
@testable import HeyChompMobile

@MainActor @Suite("Widget do projeto e cartões") struct ProjectWidgetTests {
    private let bots = ["CTO", "PO", "Dev", "QA", "Revisor"].enumerated().map { SnapshotTeam.Bot(id: UUID(), name: $1, color: [0x7FA6F8, 0xF2734B, 0x2BB5A8, 0xB98BF5, 0xF2C14B][$0], trait: [.cap, .tie, .glasses, .headphones, .pencil][$0]) }
    private func team(_ who: Int?, done: Bool = false, at date: Date = .now) -> SnapshotTeam {
        SnapshotTeam(id: UUID(), name: "HeyChomp", bots: bots, work: who.map { .init(bot: bots[$0].id, steps: done ? ["Revisar o botão"] : ["Revisar o botão", "lendo arquivos"], isDone: done, date: date) })
    }

    @Test func aHistoriaSegueANoticiaDoMac() {
        let now = Date.now
        let working = ProjectScript.entries(team(2), from: now).map(\.stage)
        #expect(Array(working.prefix(4)) == [.team, .names, .work(0), .work(1)])
        #expect(working.last == .team)
        // Trabalho que já vinha andando aparece na hora, no passo de agora.
        #expect(ProjectScript.entries(team(2, at: now.addingTimeInterval(-60)), from: now).first?.stage == .work(1))
        let entries = ProjectScript.entries(team(2), from: now)
        #expect(zip(entries, entries.dropFirst()).allSatisfy { $0.date < $1.date })
        #expect(ProjectScript.entries(team(2, done: true), from: now).map(\.stage) == [.work(0), .done, .team])
        // Notícia velha não mostra ninguém trabalhando, nem pronto de novo.
        for old in [team(2, at: now.addingTimeInterval(-3600)), team(2, done: true, at: now.addingTimeInterval(-300))] {
            let entries = ProjectScript.entries(old, from: now)
            #expect(entries.map(\.stage) == [.team] && entries[0].team?.work == nil)
        }
        #expect(ProjectScript.entries(nil, from: now).allSatisfy { $0.stage == .team })
    }

    /// O widget lê o recado do Mac sem o app: o que o Mac grava tem de abrir aqui, e só vale quando é mais novo.
    @Test func oWidgetLeORecadoDoMacSozinho() throws {
        let team = team(nil), dev = team.bots[2], now = Date.now, before = now.addingTimeInterval(-900)
        var saved = TeamSnapshot(); saved.teams = [team]; saved.macAt = before; saved.working = [SnapshotRow(title: "PO")]; saved.latest = [SnapshotRow(title: "CTO", detail: "plano")]
        let permit = CloudReply.Permit(id: "p", bot: dev.id.uuidString, title: "t", place: "l", summary: "s")
        let work = MacNow(mac: "m", name: "Mac", date: now, needs: [.init(permit: permit, date: now)], works: [.init(who: dev.id.uuidString, name: "Dev", talk: "x", text: "Corrigir", step: "`lendo`", since: before)])
        func read(_ news: MacNow) throws -> MacGlance { try JSONDecoder().decode(MacGlance.self, from: JSONEncoder().encode(news)) }
        let live = saved.hearing(try read(work), at: now)
        #expect(live.working?.map(\.title) == ["Dev"] && live.working?[0].detail == "lendo" && live.working?[0].bot == dev && live.macAt == now)
        #expect(live.teams?[0].work?.bot == dev.id && live.teams?[0].work?.steps.first == "Corrigir" && live.teams?[0].work?.isDone == false)
        #expect(live.latest == saved.latest)
        // Terminou: sai de quem trabalha e entra no que acabou de sair, uma vez só.
        let over = MacNow(mac: "m", name: "Mac", date: now, done: .init(id: "d", who: dev.id.uuidString, name: "Dev", talk: "x", text: "Pronto", failed: false, date: now))
        let end = live.hearing(try read(over), at: now), later = saved.hearing(try read(over), at: now)
        #expect(end == live && later.working == [] && later.latest?.map(\.title) == ["Dev", "CTO"] && later.teams?[0].work?.isDone == true)
        // Notícia mais velha que a do app não volta no tempo, e Mac calado há dez minutos não trabalha.
        var old = work; old.date = before.addingTimeInterval(-1)
        #expect(saved.hearing(try read(old), at: now) == saved && saved.hearing(nil, at: now) == saved)
        #expect(saved.hearing(try read(work), at: now.addingTimeInterval(700)).working == [])
        #expect(CloudDesk.now + "m" == MacGlance.item("m") && PrivateCloud.asks == "Pedidos" && PrivateCloud.container == "iCloud.com.heychomp")
    }

    @Test func oWidgetMostraORostoDoBotEOQueOMacDisseAgora() throws {
        let qa = Bot(name: "QA", job: "", color: 0xB98BF5, trait: .sprout), old = Date.now.addingTimeInterval(-600)
        func line(_ who: String, _ name: String, _ text: String?) -> CloudBoard.Row { .init(id: name, who: who, name: name, text: text, date: old) }
        var board = CloudBoard(mac: "m", date: old, awake: false, asked: 0, handed: 0, delivered: [], running: [line("sig", "Chomp", nil)], latest: [line(qa.id.uuidString, "QA", "Rodei `swift test`\n**tudo** certo")], routines: [], people: [], bots: [])
        let first = SnapshotRow.mac(board, nil) { $0 == qa.id ? qa : nil }
        #expect(first.latest[0].bot?.name == "QA" && first.latest[0].agent == nil && first.latest[0].detail == "Rodei swift test tudo certo")
        #expect(!first.working[0].detail.isEmpty && first.at == old)
        // O recado de agora vale mais que o resumo antigo: o Chomp já parou e quem trabalha é o QA.
        let now = MacNow(mac: "m", name: "Mac", date: .now, works: [.init(who: qa.id.uuidString, name: "QA", talk: "t", text: "pedido", step: "lendo arquivos", since: .now)])
        let live = SnapshotRow.mac(board, now) { $0 == qa.id ? qa : nil }
        #expect(live.working.map(\.title) == ["QA"] && live.working[0].detail == "lendo arquivos" && live.at == now.date)
        board.date = .now.addingTimeInterval(60)
        #expect(SnapshotRow.mac(board, now) { _ in nil }.working.map(\.title) == ["Chomp"])
        #expect((Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]) == [AwayRefresh.id])
    }

    @Test func aCenaVemDoPedidoEUmaFormaNovaViraPorta() throws {
        #expect(PermitScene(tool: "trash", kind: "delete", target: "/Users/a/nota.txt") == PermitScene(.hole, "nota.txt"))
        #expect(PermitScene(tool: "create_event", kind: "write", target: "Dentista").shape == .gate)
        #expect(PermitScene(tool: "create_event", kind: "write", target: "Dentista", start: .now, minutes: 30).shape == .day)
        #expect(PermitScene(tool: "github", kind: "publish", target: "loja/site").shape == .branch)
        let newer = try JSONDecoder().decode(PermitScene.self, from: Data(#"{"form":"foguete","name":"x"}"#.utf8))
        #expect(newer.shape == .gate)
    }

    @Test func aRespostaSaiUmaVezSo() async throws {
        let reply = PermitReply(); var count = 0
        reply.answer(true, calm: false) { count += 1 }
        reply.answer(false, calm: false) { count += 10 }
        #expect(reply.allowed && count == 0)
        reply.deliver(); reply.deliver()
        try await Task.sleep(for: .seconds(PermitReply.length + 0.5))
        #expect(count == 1)
    }
}
