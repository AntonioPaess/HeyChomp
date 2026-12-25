import SwiftUI

/// Escolha do modelo desta conversa: "Automático" deixa o motor rotear.
struct EngineModelPicker: View {
  @ObservedObject var chat: LocalChatViewModel
  let conversationID: String
  @Environment(\.locale) private var locale

  /// Nome curto no botão: o modelo escolhido ou, no padrão da conta, só o provedor.
  static func title(_ model: ModelRef) -> String {
    model.model == "default" ? TurnRunner.providerName(model.provider) : ModelName.title(model)
  }

  static func reason(_ item: UnavailableModel, english en: Bool) -> String {
    switch item.reason {
    case .off: en ? "Turned off in Settings" : "Desligado em Ajustes, Modelos de IA"
    case .login: en ? "Sign in under Settings, AI models" : "Falta entrar na conta em Ajustes, Modelos de IA"
    case .missing: en ? "Not running on this Mac" : "Não está aberto neste Mac"
    case .other(let message): message
    }
  }

  /// Programas gratuitos que rodam modelos no próprio Mac.
  private static let localApps: [ProviderID: (path: String, site: String)] = [
    .ollama: ("/Applications/Ollama.app", "https://ollama.com/download"),
    .lmStudio: ("/Applications/LM Studio.app", "https://lmstudio.ai"),
  ]

  private var en: Bool { locale.language.languageCode?.identifier == "en" }

  var body: some View {
    let choice = chat.engineChoice[conversationID]
    let automatic = en ? "Automatic" : "Automático"
    Menu {
      Toggle(isOn: Binding(get: { choice == nil }, set: { _ in chat.chooseEngineModel(nil, for: conversationID) })) {
        Text(verbatim: automatic)
        Text(verbatim: en ? "picks the model for each request" : "escolhe o modelo para cada pedido")
      }
      if chat.engineModels.isEmpty && chat.unavailableModels.isEmpty {
        Text(verbatim: en ? "Looking for models…" : "Procurando modelos…")
      }
      group(.subscription, en ? "Your subscriptions" : "Suas assinaturas", choice)
      group(.apiKey, en ? "API keys, billed separately" : "Chaves de API, cobradas à parte", choice)
      group(.appleCloud, en ? "Apple's private cloud" : "Nuvem privada da Apple", choice)
      group(.onDevice, en ? "On this Mac" : "Neste Mac, sem internet", choice)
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
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await chat.loadEngineModels() }
    }
  }

  @ViewBuilder private func group(_ cost: ProviderCost, _ title: String, _ choice: ModelRef?) -> some View {
    let ready = chat.engineModels.filter { ProviderCost.of($0.provider) == cost }
    let missing = chat.unavailableModels.filter { ProviderCost.of($0.provider) == cost }
    if !ready.isEmpty || !missing.isEmpty {
      Section {
        ForEach(ready.map(\.provider).reduce(into: [ProviderID]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { provider in
          let models = ready.filter { $0.provider == provider }
          if models.count == 1 {
            option(models[0], TurnRunner.providerName(provider), choice)
          } else {
            Menu {
              ForEach(models, id: \.self) { model in
                option(model, model.model == "default" ? (en ? "Account default" : "Padrão da conta") : ModelName.title(model), choice)
              }
            } label: {
              Text(verbatim: TurnRunner.providerName(provider))
            }
          }
        }
        ForEach(missing, id: \.provider) { unavailable($0) }
      } header: { Text(verbatim: title) }
    }
  }

  private func option(_ model: ModelRef, _ title: String, _ choice: ModelRef?) -> some View {
    Toggle(isOn: Binding(get: { choice == model }, set: { _ in chat.chooseEngineModel(model, for: conversationID) })) {
      Text(verbatim: title)
    }
  }

  @ViewBuilder private func unavailable(_ item: UnavailableModel) -> some View {
    if item.reason == .missing, let app = Self.localApps[item.provider] {
      let installed = FileManager.default.fileExists(atPath: app.path)
      Button {
        if installed { NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) }
        else if let site = URL(string: app.site) { NSWorkspace.shared.open(site) }
      } label: {
        let name = TurnRunner.providerName(item.provider)
        Text(verbatim: installed ? (en ? "Open \(name)" : "Abrir o \(name)") : (en ? "Get \(name)…" : "Baixar o \(name)…"))
        Text(verbatim: en ? "free, runs models on your Mac" : "gratuito, roda modelos no seu Mac")
      }
    } else {
      Button {} label: {
        Text(verbatim: TurnRunner.providerName(item.provider))
        Text(verbatim: Self.reason(item, english: en))
      }.disabled(true)
    }
  }
}
