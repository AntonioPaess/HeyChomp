import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineFinishCheckTests {
    struct SlowJudge: FinishJudge {
      func judge(prompt: String) async throws -> String {
        try await Task.sleep(for: .seconds(31))
        return #"{"verdict":"continue"}"#
      }
    }

    struct ThrowingJudge: FinishJudge {
      struct Boom: Error {}
      func judge(prompt: String) async throws -> String { throw Boom() }
    }

    struct DeafJudge: FinishJudge {
      func judge(prompt: String) async throws -> String {
        await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
          DispatchQueue.global().async {
            Thread.sleep(forTimeInterval: 2)
            c.resume(returning: #"{"verdict":"continue"}"#)
          }
        }
      }
    }

    struct FixedJudge: FinishJudge {
      let answer: String
      func judge(prompt: String) async throws -> String { answer }
    }

    @Test("Só trabalho é conferido: passo com efeito, ou resposta que diz que fez ou promete fazer")
    func work() {
      let read = CompletedStep(tool: "read_file", summary: "a", idempotencyKey: "a", hadEffect: false)
      let write = CompletedStep(tool: "write_file", summary: "b", idempotencyKey: "b", hadEffect: true)
      #expect(FinishCheck.isWork(answer: "Oi", steps: [write]) && FinishCheck.isWork(answer: "Terminei a página.", steps: []) && FinishCheck.isWork(answer: "Certo, agora vou criar os testes.", steps: [read]))
      #expect(!FinishCheck.isWork(answer: "Um rebase reescreve o histórico.", steps: [read]) && !FinishCheck.isWork(answer: #"{"title":"criei"}"#, steps: [write]))
    }

    @Test("G31.28 lê o veredito em JSON, mesmo com texto em volta")
    func parsing() {
      #expect(
        FinishCheck.parse(#"{"verdict":"continue","missing":"faltou anexar o PDF"}"#)
          == FinishResult(verdict: .continue, missing: "faltou anexar o PDF"))
      #expect(
        FinishCheck.parse("Claro! ```json {\"verdict\":\"done\"} ```")
          == FinishResult(verdict: .done, missing: nil))
      #expect(FinishCheck.parse(#"{"verdict":"needs_user","missing":"x"}"#).verdict == .needsUser)
      #expect(FinishCheck.parse(#"{"verdict":"blocked"}"#).verdict == .blocked)
      #expect(FinishCheck.parse("lixo sem json") == FinishResult(verdict: .done, missing: nil))
      #expect(FinishCheck.parse("{quebrado") == FinishResult(verdict: .done, missing: nil))
      #expect(FinishCheck.parse(#"{"verdict":"talvez"}"#).verdict == .done)
    }

    @Test("G31.29 juiz lento ou com erro não trava o turno")
    func slowOrFailing() async {
      let slow = await FinishCheck.run(
        request: "a", answer: "b", steps: [], judge: SlowJudge(), timeout: .milliseconds(50))
      #expect(slow == FinishResult(verdict: .done, missing: nil))
      let failing = await FinishCheck.run(
        request: "a", answer: "b", steps: [], judge: ThrowingJudge(), timeout: .milliseconds(50))
      #expect(failing == FinishResult(verdict: .done, missing: nil))
      let clock = ContinuousClock()
      let start = clock.now
      let deaf = await FinishCheck.run(
        request: "a", answer: "b", steps: [], judge: DeafJudge(), timeout: .milliseconds(50))
      #expect(deaf == FinishResult(verdict: .done, missing: nil))
      #expect(clock.now - start < .seconds(1))
      let cancelStart = clock.now
      let caller = Task {
        await FinishCheck.run(
          request: "a", answer: "b", steps: [], judge: SlowJudge(), timeout: .seconds(30))
      }
      try? await Task.sleep(for: .milliseconds(50))
      caller.cancel()
      #expect(await caller.value == FinishResult(verdict: .done, missing: nil))
      #expect(clock.now - cancelStart < .seconds(1))
      let ok = await FinishCheck.run(
        request: "a", answer: "b", steps: [],
        judge: FixedJudge(answer: #"{"verdict":"continue","missing":"m"}"#))
      #expect(ok == FinishResult(verdict: .continue, missing: "m"))
    }

    @Test("G31.30 o prompt corta pedido e resposta longos")
    func promptLimits() {
      let steps = (0..<100).map {
        CompletedStep(
          tool: "t\($0)", summary: String(repeating: "s", count: 500), idempotencyKey: "k\($0)",
          hadEffect: true)
      }
      let prompt = FinishCheck.prompt(
        request: String(repeating: "§", count: 10_000),
        answer: String(repeating: "¶", count: 20_000), steps: steps)
      #expect(prompt.filter { $0 == "§" }.count <= 2_000)
      #expect(prompt.filter { $0 == "¶" }.count <= 4_000)
      #expect(prompt.filter { $0 == "§" }.count >= 1_900)
      #expect(prompt.components(separatedBy: "\n").filter { $0.hasPrefix("- t") }.count <= 40)
      #expect(prompt.contains("verdict"))
    }
  }
}
