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
