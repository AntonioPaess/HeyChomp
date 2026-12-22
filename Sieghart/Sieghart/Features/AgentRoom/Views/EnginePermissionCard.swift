import SwiftUI

/// Cartão de permissão do motor: quem pede, o que vai fazer e em quê.
struct EnginePermissionCard: View {
  enum Choice: Equatable {
    case once, always, deny

    func title(english: Bool) -> String {
      switch self {
      case .once: english ? "Allow once" : "Permitir uma vez"
      case .always: english ? "Always for this bot" : "Sempre para este bot"
      case .deny: english ? "Deny" : "Negar"
      }
    }
  }

  let request: ActionRequest
  let onAnswer: (Choice) -> Void
  @Environment(\.locale) private var locale

  /// Gasto sempre pergunta: não oferece "Sempre para este bot".
  static func choices(for kind: ActionKind) -> [Choice] {
    kind == .spend ? [.once, .deny] : [.once, .always, .deny]
  }

  private var english: Bool { locale.language.languageCode?.identifier == "en" }
  private var agentName: String {
    LocalChatPersona(rawValue: request.agent.id)?.title ?? request.agent.id
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(english ? "\(agentName) needs your permission" : "\(agentName) precisa da sua permissão")
        .font(.callout.weight(.semibold))
      VStack(alignment: .leading, spacing: 2) {
        if let detail = request.detail {
          // O pedido inteiro, para ninguém aprovar um comando sem ver o fim dele.
          ScrollView {
            Text(verbatim: detail).font(.caption.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(height: 120)
        } else if !request.summary.isEmpty {
          Text(verbatim: request.summary).fixedSize(horizontal: false, vertical: true)
        }
        Text(verbatim: request.target.isEmpty ? request.tool : "\(request.tool): \(request.target)")
          .foregroundStyle(CompanionStyle.muted)
          .lineLimit(2).truncationMode(.middle)
          .help(request.target)
      }
      .font(.caption).textSelection(.enabled)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { buttons }
        VStack(alignment: .leading, spacing: 6) { buttons }
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    .accessibilityElement(children: .contain)
  }

  private var buttons: some View {
    ForEach(Self.choices(for: request.kind), id: \.self) { choice in
      Button(choice.title(english: english)) { onAnswer(choice) }
        .buttonStyle(CompanionButtonStyle(compact: true))
    }
  }
}
