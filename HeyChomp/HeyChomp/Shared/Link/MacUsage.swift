import Foundation

/// O uso de IA do Mac, pronto para mostrar no iPhone. Os valores já vêm escritos na moeda
/// escolhida no Mac: refazer a conta no iPhone daria dois números para a mesma coisa.
struct MacUsage: Codable, Equatable, Sendable {
    struct Share: Codable, Equatable, Identifiable, Sendable {
        var name: String
        var value: String
        /// Parte do projeto, de 0 a 1.
        var part: Double
        var answers: Int
        var tokens: Int
        var id: String
    }

    /// Um trabalho: quem fez, quando e quanto usou. O texto do pedido vai cortado.
    struct Job: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var who: String
        var date: Date
        var value: String
    }

    struct Group: Codable, Equatable, Identifiable, Sendable {
        var id: String
        /// Vazio: a equipe fixa.
        var name: String
        var value: String
        var part: Double
        var answers: Int
        var limit: String?
        var limitPart: Double?
        var bots: [Share]
        var models: [Share]
        /// Do dia 1 até hoje.
        var days: [Double]
        var jobs: [Job]
    }

    /// Quanto do plano já foi, como o próprio serviço informa.
    struct Limit: Codable, Equatable, Identifiable, Sendable {
        var provider: String
        /// Duração da janela em minutos; `nil` quando o serviço não diz.
        var minutes: Int?
        var scope: String?
        var used: Double
        var resetsAt: Date?
        var id: String { "\(provider)-\(minutes ?? 0)-\(scope ?? "")" }

        var title: String {
            let window: String = switch minutes {
            case 10_080?: tr("semana", "week")
            case let value? where value >= 1_440 && value % 1_440 == 0: tr("\(value / 1_440) dias", "\(value / 1_440) days")
            case let value? where value >= 60: "\(value / 60) h"
            case let value? where value > 0: "\(value) min"
            default: tr("janela atual", "current window")
            }
            return [provider, scope, window].compactMap { $0 }.joined(separator: " · ")
        }
    }

    var updatedAt: Date
    /// Mês a que os valores se referem.
    var month: Date
    var total: String
    var answers: Int
    var groups: [Group]
    var limits: [Limit]
}
