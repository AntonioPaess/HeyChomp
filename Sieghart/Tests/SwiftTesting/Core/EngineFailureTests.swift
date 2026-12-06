import Foundation
import Testing

extension LogicTests {
  @Suite(.tags(.engine))
  struct EngineFailureTests {
    @Test("G31.01 classifica falhas por status e texto")
    func classifies() {
      let reset = Date(timeIntervalSince1970: 1_800_000_000)
      let cases: [(Int?, String, FailureCause)] = [
        (429, "Rate limit exceeded", .rateLimit),
        (529, "overloaded", .overloaded),
        (401, "invalid x-api-key", .authentication),
        (402, "credit balance is too low", .noCredit),
        (nil, "You've hit your usage limit", .usageLimit),
        (nil, "The request timed out", .timeout),
        (nil, "could not connect to the server", .network),
        (400, "I can't help with that", .refusal),
        (nil, "max_tokens reached", .outputLimit),
        (500, "boom", .unknown),
        (503, "service unavailable", .overloaded),
        (408, "request timeout", .timeout),
        (504, "gateway", .timeout),
        (403, "forbidden", .authentication),
        (429, "You've hit your usage limit", .usageLimit),
        (nil, "Invalid credentials", .authentication),
        (nil, "erro de rede", .network),
        (nil, "Connection refused", .network),
        (nil, "predefined value was shredded", .unknown),
      ]
      for (status, message, cause) in cases {
        let failure = FailureClassifier.classify(statusCode: status, message: message, resetsAt: reset)
        #expect(failure.cause == cause, "\(message)")
        #expect(failure.message == message)
      }
      let usage = FailureClassifier.classify(
        statusCode: nil, message: "You've hit your usage limit", resetsAt: reset)
      #expect(usage.resetsAt == reset)
    }

    @Test("G31.02 só recusa e limite de saída não trocam de modelo")
    func switching() {
      for cause in FailureCause.allCases {
        #expect(cause.switchesModel == (cause != .refusal && cause != .outputLimit), "\(cause)")
      }
    }

    @Test("G31.03 tipos da fronteira fazem ida e volta em JSON")
    func roundTrip() throws {
      let ref = ModelRef(provider: .ollama, model: "qwen3:14b", account: nil)
      #expect(try JSONDecoder().decode(ModelRef.self, from: JSONEncoder().encode(ref)) == ref)
      let failure = ProviderFailure(
        cause: .usageLimit, message: "x", resetsAt: Date(timeIntervalSince1970: 1_800_000_000))
      #expect(
        try JSONDecoder().decode(ProviderFailure.self, from: JSONEncoder().encode(failure)) == failure)
    }
  }
}
