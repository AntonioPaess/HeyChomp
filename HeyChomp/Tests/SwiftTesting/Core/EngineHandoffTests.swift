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

    @Test("G31.18 quem assume recebe o bilhete, o texto pela metade, os arquivos e os comandos")
    func note() {
      func step(_ tool: String, _ target: String?) -> CompletedStep { CompletedStep(tool: tool, summary: tool, idempotencyKey: "\(tool)-\(target ?? "")", hadEffect: true, target: target) }
      let steps = [step("write_file", "Login.swift"), step("run_command", "swift test"), step("edit_file", "Login.swift"), step("open_file", "x.html"), step("mail", nil)]
      #expect(steps.changedFiles == ["Login.swift"] && steps.commands == ["swift test"])
      let failure = ProviderFailure(cause: .usageLimit, message: "x", resetsAt: nil)
      let pack = HandoffPack.build(HandoffInput(summary: String(repeating: "a", count: 9_000), entries: [], openPlan: [], note: "Feito: tela", unfinished: "Estou no passo 3", changedFiles: steps.changedFiles, commands: steps.commands, steps: steps, interrupted: (codex, failure), targetContextTokens: 272_000))
      #expect(["Feito: tela", "Estou no passo 3", "arquivo: Login.swift", "comando: swift test"].allSatisfy(pack.contains))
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
      let failure = ProviderFailure(cause: .usageLimit, message: "x", resetsAt: nil)
      let effects = (0..<3).map {
        CompletedStep(tool: "mail", summary: "envio \($0)", idempotencyKey: "tiny-\($0)", hadEffect: true)
      }
      let tiny = HandoffPack.build(
        input(entries: entries, steps: effects, interrupted: (codex, failure), tokens: 1_000))
      #expect(tiny.contains("Não repita passos com efeito; confira o estado antes de continuar"))
      for i in 0..<3 { #expect(tiny.contains("tiny-\(i)")) }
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

    @Test("G31.16b muitos passos com efeito nunca são cortados")
    func manySteps() {
      let steps = (0..<40).map {
        CompletedStep(
          tool: "t\($0)", summary: String(repeating: "r", count: 100), idempotencyKey: "key-\($0)",
          hadEffect: $0 % 2 == 0)
      }
      let entries = (0..<300).map { entry("m\($0)", String(repeating: "a", count: 1000), $0) }
      let failure = ProviderFailure(cause: .network, message: "x", resetsAt: nil)
      for tokens in [272_000, 32_768, 1_000] {
        let pack = HandoffPack.build(
          input(entries: entries, steps: steps, interrupted: (codex, failure), tokens: tokens))
        #expect(pack.contains("Não repita passos com efeito; confira o estado antes de continuar"))
        for i in stride(from: 0, to: 40, by: 2) { #expect(pack.contains("key-\(i)"), "\(tokens) \(i)") }
      }
    }

    @Test("G31.16c chaves de OpenRouter, Google, xAI e bearer minúsculo são removidas")
    func providerKeyShapes() {
      let redacted = "chave [segredo removido] fim"
      #expect(SecretRedactor.redact("chave sk-or-v1-0123456789abcdef0123456789abcdef fim") == redacted)
      #expect(SecretRedactor.redact("chave AIzaSyA1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q fim") == redacted)
      #expect(SecretRedactor.redact("chave xai-AbCdEf0123456789GhIjKlMn fim") == redacted)
      #expect(SecretRedactor.redact("chave bearer eyJhbGciOiJIUzI1NiJ9.abc.def fim") == redacted)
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
