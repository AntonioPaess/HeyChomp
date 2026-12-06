import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineHandoffTests {
    let codex = ModelRef(provider: .codex, model: "gpt", account: nil)

    private func input(
      entries: [TranscriptEntry] = [], steps: [CompletedStep] = [],
      interrupted: (model: ModelRef, failure: ProviderFailure)? = nil,
      tokens: Int = 272_000
    ) -> HandoffInput {
      HandoffInput(
        summary: "Resumo da conversa", entries: entries, openPlan: ["passo A", "passo B"],
        changedFiles: ["a.swift"], commands: ["swift build"], steps: steps,
        interrupted: interrupted, targetContextTokens: tokens)
    }

    private func entry(_ id: String, _ text: String, _ n: Int = 0) -> TranscriptEntry {
      TranscriptEntry(
        id: id, role: "user", text: text, date: Date(timeIntervalSince1970: 1_800_000_000 + Double(n)))
    }

    @Test("G31.14 teto do pacote")
    func ceiling() {
      #expect(HandoffPack.budget(contextTokens: 272_000) == 32_000)
      #expect(HandoffPack.budget(contextTokens: 32_768) == 13_107)
      let entries = (0..<300).map { entry("m\($0)", String(repeating: "a", count: 1000), $0) }
      for tokens in [272_000, 32_768] {
        let pack = HandoffPack.build(input(entries: entries, tokens: tokens))
        #expect(pack.count <= HandoffPack.budget(contextTokens: tokens), "\(tokens)")
        #expect(pack.contains("[id: m299]"))
      }
    }

    @Test("G31.15 mensagem gigante é cortada no meio com marcador e id")
    func giantMessage() {
      let text = String(repeating: "x", count: 200_000) + "👍🏽"
      let pack = HandoffPack.build(input(entries: [entry("m1", text)]))
      #expect(pack.contains("[… omitido; use history_read com o id m1 …]"))
      #expect(pack.hasSuffix("👍🏽"))
      #expect(String(decoding: Array(pack.utf16), as: UTF16.self) == pack)
      #expect(pack.count <= 32_000)
    }

    @Test("G31.16 troca no meio do turno informa quem parou e o que já foi feito")
    func midTurn() {
      let steps = [
        CompletedStep(tool: "files", summary: "leu o arquivo", idempotencyKey: "k-1", hadEffect: false),
        CompletedStep(tool: "mail", summary: "enviou o e-mail", idempotencyKey: "k-2", hadEffect: true),
      ]
      let failure = ProviderFailure(cause: .usageLimit, message: "x", resetsAt: nil)
      let pack = HandoffPack.build(input(steps: steps, interrupted: (codex, failure)))
      for piece in [
        "codex", "gpt", "usageLimit", "leu o arquivo", "enviou o e-mail", "k-1", "k-2",
        "Não repita passos com efeito; confira o estado antes de continuar",
      ] {
        #expect(pack.contains(piece), "\(piece)")
      }
    }

    @Test("G31.17 segredos são removidos")
    func secrets() {
      let secrets = [
        "sk-ant-api03-abcDEF123_456-xyz", "sk-proj-abc123DEF456_ghi", "ghp_abcdefghijklmnopqrstuvwxyz0123",
        "xoxb-1234-5678-abcdef", "AKIAABCDEFGHIJKLMNOP", "Bearer eyJhbGciOiJIUzI1NiJ9.abc.def",
      ]
      for s in secrets {
        #expect(SecretRedactor.redact("chave \(s) fim") == "chave [segredo removido] fim", "\(s)")
      }
      let pack = HandoffPack.build(input(entries: [entry("m1", "use \(secrets[0])")]))
      #expect(!pack.contains("api03"))
      #expect(pack.contains("[segredo removido]"))
    }
  }
}
