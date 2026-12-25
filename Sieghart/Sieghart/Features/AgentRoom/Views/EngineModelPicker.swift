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

  private var en: Bool { locale.language.languageCode?.identifier == "en" }

  /// Quem paga: aparece embaixo do nome no menu.
  static func cost(_ provider: ProviderID, english: Bool) -> String {
    switch ProviderCost.of(provider) {
    case .subscription: english ? "your subscription" : "sua assinatura"
    case .apiKey: english ? "API key, billed separately" : "chave de API, cobrado à parte"
    case .appleCloud: english ? "Apple's private cloud, free" : "nuvem privada da Apple, sem custo"
    case .onDevice: english ? "on your Mac, free" : "no seu Mac, sem custo"
    }
  }

  var body: some View {
    let choice = chat.engineChoice[conversationID]
    let automatic = en ? "Automatic" : "Automático"
    Menu {
      Toggle(isOn: Binding(get: { choice == nil }, set: { _ in chat.chooseEngineModel(nil, for: conversationID) })) {
        Text(verbatim: automatic)
        Text(verbatim: en ? "picks the model for each request" : "escolhe o modelo para cada pedido")
      }
      Divider()
      ForEach(chat.engineModels, id: \.self) { model in
        Toggle(isOn: Binding(get: { choice == model }, set: { _ in chat.chooseEngineModel(model, for: conversationID) })) {
          Text(verbatim: Self.title(model))
          Text(verbatim: Self.cost(model.provider, english: en))
        }
      }
    } label: {
      HStack(spacing: 6) {
        Text(verbatim: choice.map(Self.title) ?? automatic).lineLimit(1).truncationMode(.middle)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
      }
      .font(.system(size: 12)).foregroundStyle(CompanionStyle.ink)
      .padding(.horizontal, 10).frame(height: 26)
      .background(Color.white.opacity(0.10), in: SoftRect())
      .contentShape(SoftRect())
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    .frame(maxWidth: 220, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
    .help(en ? "Model for this conversation" : "Modelo desta conversa")
    .accessibilityLabel(en ? "Model for this conversation" : "Modelo desta conversa")
    .task(id: conversationID) { await chat.loadEngineModels() }
  }
}
