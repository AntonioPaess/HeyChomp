import SwiftUI

/// Aviso de que a tela lida neste turno foi para um modelo de fora do Mac (spec §9.5).
struct EngineScreenNotice: View {
  @ObservedObject var host: EngineHost
  @Environment(\.locale) private var locale

  var body: some View {
    if let provider = host.screenSharedWith {
      let name = TurnRunner.providerName(provider)
      Label(
        locale.language.languageCode?.identifier == "en"
          ? "Screen content sent to \(name)" : "Conteúdo da tela enviado para \(name)",
        systemImage: "rectangle.on.rectangle")
        .font(.caption).foregroundStyle(CompanionStyle.muted)
    }
  }
}
