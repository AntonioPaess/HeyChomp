import SwiftUI

/// Escolha do modelo desta conversa: "Automático" deixa o motor rotear.
struct EngineModelPicker: View {
  @ObservedObject var chat: LocalChatViewModel
  let conversationID: String
  @Environment(\.locale) private var locale

  /// "Provedor · modelo"; o padrão da CLI ou da Apple mostra só o provedor.
  static func title(_ model: ModelRef) -> String {
    let provider = TurnRunner.providerName(model.provider)
    return model.model == "default" ? provider : "\(provider) · \(model.model)"
  }

  private var automatic: String {
    locale.language.languageCode?.identifier == "en" ? "Automatic" : "Automático"
  }

  var body: some View {
    let choice = chat.engineChoice[conversationID]
    Menu {
      Button(automatic) { chat.chooseEngineModel(nil, for: conversationID) }
      Divider()
      ForEach(chat.engineModels, id: \.self) { model in
        Button(Self.title(model)) { chat.chooseEngineModel(model, for: conversationID) }
      }
    } label: {
      Text(verbatim: choice.map(Self.title) ?? automatic)
        .font(AdaRoomTheme.badgeFont(size: 9.5)).lineLimit(1)
    }
    .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: 200, alignment: .leading)
    .task(id: conversationID) { await chat.loadEngineModels() }
  }
}
