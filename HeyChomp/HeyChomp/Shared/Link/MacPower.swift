import Foundation

/// O Keep Awake de um Mac, como ele está agora. Só o Mac escreve.
struct MacPower: Codable, Equatable, Sendable {
    var mac: String
    var name: String
    var date = Date.now
    var on: Bool
    /// Segurando de verdade. Ligado sem segurar: falta algo de `waits`.
    var holding: Bool
    /// "power", "display" ou "apps".
    var waits: [String] = []
    var end: Date?
    var plan: AwakePlan
    /// Quantos apps a pessoa escolheu no Mac como condição.
    var apps = 0

    /// Passado o prazo, ele já desligou, mesmo que a notícia ainda não tenha chegado.
    func isOn(_ now: Date = .now) -> Bool { on && (end.map { $0 > now } ?? true) }
    func says(sameAs other: MacPower?) -> Bool { guard var other else { return false }; other.date = date; return self == other }
}

/// Como a pessoa quer o Mac acordado.
struct AwakePlan: Codable, Equatable, Sendable {
    enum Mode: String, Codable, Sendable, CaseIterable { case duration, until, indefinite }
    var mode = Mode.duration
    var minutes = 60
    var until = Date.now.addingTimeInterval(3600)
    var keepsDisplay = false
    var onlyOnPower = false
    var onlyWithDisplay = false
}

/// O que a pessoa pediu do iPhone. O Mac apaga depois de usar.
struct PowerWish: Codable, Equatable, Sendable, Identifiable {
    enum Act: String, Codable, Sendable { case start, stop, change }
    var id = UUID().uuidString
    var mac: String
    var act: Act
    var plan: AwakePlan
    var date = Date.now
    /// Um pedido que o Mac só vê horas depois não vale mais: "por 2 horas" era a partir daquela hora.
    static let lasts: TimeInterval = 600
    func isLate(_ now: Date = .now) -> Bool { now.timeIntervalSince(date) > Self.lasts }
}
