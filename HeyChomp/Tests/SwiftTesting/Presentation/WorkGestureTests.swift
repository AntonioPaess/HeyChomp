import Foundation
import Testing

@MainActor private final class GestureHost: EngineChatHosting {
  let events: [EngineEvent]
  init(_ events: [EngineEvent]) { self.events = events }
  func turn(
    _ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String,
    conversationID: String?, userChoice: ModelRef?
  ) async -> AsyncStream<EngineEvent> {
    let events = events
    return AsyncStream { continuation in
      for event in events { continuation.yield(event) }
      continuation.finish()
    }
  }
  func respond(_ key: String, allow: Bool, always: Bool) async {}
}

@Suite("Personagem reage ao trabalho real") @MainActor struct WorkGestureTests {
  @Test("A frase começa pelo passo de verdade, só varia no mesmo passo e o que é da pessoa nunca varia") func phrases() {
    for en in [true, false] {
      for gesture in [WorkGesture.thinking, .researching, .files, .acting, .drawing, .answering] {
        let step = gesture.title(en)
        #expect(WorkPhrase.text(step, after: 0) == step && WorkPhrase.text(step, after: 5) != step && WorkPhrase.text(step, after: -3) == step)
      }
      #expect(WorkPhrase.text(WorkGesture.asking.title(en), after: 30) == WorkGesture.asking.title(en))
    }
    #expect(MCPLink.toolTimeoutSeconds > Int(ActionGate.backgroundTimeout))
  }

  @Test("Toda ferramenta tem o gesto do que faz")
  func tools() {
    #expect(WorkGesture(tool: "list_events", agent: nil) == .researching)
    #expect(WorkGesture(tool: "edit_file", agent: nil) == .files)
    #expect(WorkGesture(tool: "draw", agent: nil) == .drawing)
    #expect(WorkGesture(tool: "run_command", agent: nil) == .acting)
    #expect(WorkGesture(tool: "ask_agent", agent: "gantt") == .teammate(.gantt))
    // Colega que não existe não aparece trabalhando.
    #expect(WorkGesture(tool: "ask_agent", agent: "bash") == .thinking)
  }

  @Test("O gerador conta pensar, pesquisar, pensar e escrever, nesta ordem")
  func order() async throws {
    let model = ModelRef(provider: .claudeCode, model: "m", account: nil)
    let generator = EngineChatGenerator(
      host: GestureHost([.started(model), .tool(ToolUse(name: "list_events")), .tool(nil), .text("oi"), .finished("oi", .done)]),
      instructions: { _ in "" })
    var seen: [WorkGesture] = []
    generator.onGesture = { seen.append($0) }
    _ = try await generator.generate(history: [LocalChatMessage(role: .user, text: "agenda")], persona: .sig, onSnapshot: { _ in })
    #expect(seen == [.thinking, .researching, .thinking, .answering])
  }

  @Test("Só comemora resposta entregue")
  func honestEnding() {
    #expect(PersonaChatMotion.next(.sig, gesture: nil, state: .completed) == PersonaChatMotion.done(.sig))
    #expect(PersonaChatMotion.next(.sig, gesture: nil, state: .failed) == .failure)
    #expect(PersonaChatMotion.next(.sig, gesture: nil, state: .interrupted) == nil)
    #expect(PersonaChatMotion.next(.ada, gesture: .files, state: .working) == .fileProcessing)
  }

  @Test("Gesto curto fica o bastante para ser visto e termina no estado atual")
  func hold() async throws {
    var shown: [WorkGesture] = []
    let hold = GestureHold { shown.append($0) }
    hold.begin(); hold.set(.files); hold.set(.thinking); hold.set(.answering)
    #expect(shown == [.thinking, .files])
    try await Task.sleep(for: .seconds(GestureHold.shortest + 0.4))
    #expect(shown == [.thinking, .files, .answering])
    hold.set(.files); hold.set(.acting); hold.end()
    let count = shown.count
    try await Task.sleep(for: .seconds(GestureHold.shortest + 0.2))
    #expect(shown.count == count)
  }

  @Test("Os pedidos prontos do Toni e a revisão da Ada saem como frase inteira")
  func asks() {
    #expect(ToniAsk.product.request("  ", "400 reais", false) == nil)
    #expect(ToniAsk.product.request("tênis de corrida", "400 reais", false) == "Acha tênis de corrida, até 400 reais")
    #expect(ToniAsk.place.request("restaurante japonês", "", false) == "Acha restaurante japonês perto de mim")
    #expect(ToniAsk.message.request("vou atrasar", "Ana", false) == "Escreve uma mensagem para Ana dizendo: vou atrasar")
    #expect(ToniAsk.trip.request("Lisbon", "May", true) == "Plan a trip to Lisbon, May")
    #expect(ToniAsk.allCases.allSatisfy { $0.fields(true).count == 2 && $0.fields(false).count == 2 })
    #expect(PullAsk.review("loja/site", 14, false).contains("#14 de loja/site") && PullAsk.review("loja/site", 14, false).contains("não publica nada"))
  }

  @Test("O palco usa o gesto do trabalho")
  func scene() {
    var snapshot = IslandSnapshot()
    snapshot.works = [IslandWork(id: "chat:1", persona: .toni, detail: "x", source: .chat("1"), gesture: .files)]
    #expect(snapshot.scene().animation == .fileProcessing)
    snapshot.works = [IslandWork(id: "chat:1", persona: .toni, detail: "x", source: .chat("1"), researching: true, gesture: .researching)]
    #expect(snapshot.scene().animation == .searching)
    snapshot.works = [IslandWork(id: "cli:1", persona: .ada, detail: "x", source: .cli)]
    #expect(snapshot.scene().animation == .working)
  }
}
