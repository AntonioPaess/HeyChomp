import SwiftUI

/// Escolha do modelo desta conversa: "Automático" deixa o motor rotear.
struct EngineModelPicker: View {
  @ObservedObject var chat: LocalChatViewModel
  let conversationID: String
  @Environment(\.locale) private var locale
  @State private var open = false

  /// Nome curto no botão: o modelo escolhido ou, no padrão da conta, só o provedor.
  static func title(_ model: ModelRef) -> String {
    model.model == "default" ? TurnRunner.providerName(model.provider) : ModelName.title(model)
  }

  private var en: Bool { locale.language.languageCode?.identifier == "en" }

  var body: some View {
    let choice = chat.engineChoice[conversationID]
    let label = en ? "Model for this conversation" : "Modelo desta conversa"
    Button { open.toggle() } label: {
      HStack(spacing: 6) {
        Text(verbatim: choice.map(Self.title) ?? (en ? "Automatic" : "Automático")).lineLimit(1).truncationMode(.middle)
        Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
          .rotationEffect(.degrees(open ? 180 : 0))
      }
      .font(.system(size: 12)).foregroundStyle(CompanionStyle.ink)
      .padding(.horizontal, 10).frame(height: 26)
      .background(CompanionStyle.edge.opacity(open ? 0.16 : 0.10), in: SoftRect())
      .contentShape(SoftRect())
    }
    .buttonStyle(PressScale())
    .frame(maxWidth: 220, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
    .help(label).accessibilityLabel(label)
    .accessibilityValue(Text(verbatim: choice.map(Self.title) ?? (en ? "Automatic" : "Automático")))
    .popover(isPresented: $open, arrowEdge: .top) {
      EngineModelPanel(
        choice: choice, models: chat.engineModels, unavailable: chat.unavailableModels, en: en
      ) { model in
        chat.chooseEngineModel(model, for: conversationID)
        open = false
      }
    }
    .task(id: conversationID) { await chat.loadEngineModels() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await chat.loadEngineModels() }
    }
  }
}

/// Coluna da esquerda do painel.
enum ModelShelf: Hashable {
  case automatic, tool(ProviderID), apple, local

  static func of(_ id: ProviderID) -> Self {
    switch id {
    case .appleOnDevice, .applePCC: .apple
    case .ollama, .lmStudio: .local
    default: .tool(id)
    }
  }
}

/// Painel do seletor: a IA à esquerda, os modelos dela à direita.
struct EngineModelPanel: View {
  let choice: ModelRef?
  let models: [ModelRef]
  let unavailable: [UnavailableModel]
  let en: Bool
  let select: (ModelRef?) -> Void
  @State private var shelf: ModelShelf
  @State private var showsOlder = false

  init(
    choice: ModelRef?, models: [ModelRef], unavailable: [UnavailableModel], en: Bool,
    shelf: ModelShelf? = nil, select: @escaping (ModelRef?) -> Void
  ) {
    self.choice = choice
    self.models = models
    self.unavailable = unavailable
    self.en = en
    self.select = select
    _shelf = State(initialValue: shelf ?? choice.map { ModelShelf.of($0.provider) } ?? .automatic)
  }

  /// Programas gratuitos que rodam modelos no próprio Mac.
  private static let localApps: [ProviderID: (path: String, site: String)] = [
    .ollama: ("/Applications/Ollama.app", "https://ollama.com/download"),
    .lmStudio: ("/Applications/LM Studio.app", "https://lmstudio.ai"),
  ]

  private var shelves: [ModelShelf] {
    var seen = Set<ModelShelf>()
    let known = (models.map(\.provider) + unavailable.map(\.provider)).map(ModelShelf.of)
    let tools = known.filter { $0 != .apple && $0 != .local && seen.insert($0).inserted }
    return [.automatic] + tools + (known.contains(.apple) ? [.apple] : []) + (known.contains(.local) ? [.local] : [])
  }

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(shelves, id: \.self) { shelfRow($0) }
        Spacer(minLength: 0)
      }
      .padding(8).frame(width: 148)
      Rectangle().fill(CompanionStyle.separator).frame(width: 1)
      ScrollView {
        VStack(alignment: .leading, spacing: 2) { content }
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .frame(width: 428, height: max(236, CGFloat(shelves.count) * 34 + 16))
    .foregroundStyle(CompanionStyle.ink)
    .background(CompanionStyle.surface)
  }

  // MARK: Esquerda

  private func shelfRow(_ item: ModelShelf) -> some View {
    let ready = item == .automatic || models.contains { ModelShelf.of($0.provider) == item }
    let current = item == (choice.map { ModelShelf.of($0.provider) } ?? .automatic)
    return Button { shelf = item; showsOlder = false } label: {
      HStack(spacing: 6) {
        Text(verbatim: name(item)).font(.system(size: 13)).lineLimit(1)
          .foregroundStyle(ready ? CompanionStyle.ink : CompanionStyle.muted)
        Spacer(minLength: 0)
        if current { Circle().fill(CompanionStyle.accent).frame(width: 6, height: 6).accessibilityHidden(true) }
      }
      .padding(.horizontal, 10).frame(height: 32)
      .background(CompanionStyle.edge.opacity(shelf == item ? 0.10 : 0), in: SoftRect())
      .contentShape(SoftRect())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(shelf == item ? .isSelected : [])
  }

  private func name(_ item: ModelShelf) -> String {
    switch item {
    case .automatic: en ? "Automatic" : "Automático"
    case .tool(let id): TurnRunner.providerName(id)
    case .apple: "Apple"
    case .local: en ? "On this Mac" : "No seu Mac"
    }
  }

  // MARK: Direita

  @ViewBuilder private var content: some View {
    let listed = models.filter { ModelShelf.of($0.provider) == shelf }
    let missing = unavailable.filter { ModelShelf.of($0.provider) == shelf }
    if shelf == .automatic {
      row(
        en ? "Automatic" : "Automático", nil,
        en ? "Picks the AI for each request and switches if one hits its limit."
          : "Escolhe a IA para cada pedido e troca se uma bater no limite.",
        chosen: choice == nil
      ) { select(nil) }
      if models.isEmpty && unavailable.isEmpty {
        Text(verbatim: en ? "Looking for models…" : "Procurando modelos…")
          .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(10)
      }
    } else {
      let split = ModelName.newest(listed)
      ForEach(split.newest, id: \.self) { modelRow($0) }
      if !split.older.isEmpty {
        Button { showsOlder.toggle() } label: {
          HStack(spacing: 6) {
            Text(verbatim: en ? "Earlier versions" : "Versões anteriores")
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).rotationEffect(.degrees(showsOlder ? 180 : 0))
          }
          .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
          .padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if showsOlder { ForEach(split.older, id: \.self) { modelRow($0) } }
      }
      ForEach(missing, id: \.provider) { missingRow($0) }
    }
  }

  private func modelRow(_ model: ModelRef) -> some View {
    let parts = title(model)
    return row(parts.name, parts.version, detail(model), chosen: choice == model) { select(model) }
  }

  private func title(_ model: ModelRef) -> (name: String, version: String?) {
    if model.provider == .appleOnDevice { return (en ? "On device" : "No aparelho", nil) }
    if model.provider == .applePCC { return ("Private Cloud", nil) }
    if model.model == "default" { return (en ? "Account default" : "Padrão da conta", nil) }
    return ModelName.parts(model)
  }

  private func detail(_ model: ModelRef) -> String? {
    switch (model.provider, model.model) {
    case (.claudeCode, "opus"): en ? "Most capable, uses more of your plan" : "O mais capaz, gasta mais do plano"
    case (.claudeCode, "sonnet"): en ? "Balanced for everyday work" : "Equilíbrio para o dia a dia"
    case (.claudeCode, "haiku"): en ? "Lightest, for quick requests" : "O mais leve, para pedidos rápidos"
    case (.appleOnDevice, _): en ? "Works offline, nothing leaves this Mac" : "Funciona sem internet, nada sai do Mac"
    case (.applePCC, _): en ? "Apple's private cloud, free" : "Nuvem privada da Apple, sem custo"
    case (.ollama, _), (.lmStudio, _): TurnRunner.providerName(model.provider)
    default: nil
    }
  }

  private func row(
    _ name: String, _ version: String?, _ detail: String?, chosen: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .center, spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: name).font(.system(size: 14)).lineLimit(1)
            if let version { Text(verbatim: version).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
          }
          if let detail {
            Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Spacer(minLength: 0)
        if chosen {
          Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(CompanionStyle.accent)
        }
      }
      .padding(.horizontal, 10).padding(.vertical, 8)
      .modifier(RowHover())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  static func reason(_ item: UnavailableModel, english en: Bool) -> String {
    switch item.reason {
    case .off: en ? "Turned off in Settings, AI models" : "Desligado em Ajustes, Modelos de IA"
    case .login: en ? "Sign in under Settings, AI models" : "Falta entrar na conta em Ajustes, Modelos de IA"
    case .missing: en ? "Not found on this Mac" : "Não encontrado neste Mac"
    case .other(let message): message
    }
  }

  @ViewBuilder private func missingRow(_ item: UnavailableModel) -> some View {
    let app = item.reason == .missing ? Self.localApps[item.provider] : nil
    let installed = app.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title(ModelRef(provider: item.provider, model: "default", account: nil), missing: true))
          .font(.system(size: 14)).foregroundStyle(app == nil ? CompanionStyle.muted : CompanionStyle.ink)
        Text(verbatim: app == nil ? Self.reason(item, english: en) : (en ? "Free, runs models on your Mac" : "Gratuito, roda modelos no seu Mac"))
          .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      if let app {
        Button(installed ? (en ? "Open" : "Abrir") : (en ? "Get" : "Baixar")) {
          if installed { NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) }
          else if let site = URL(string: app.site) { NSWorkspace.shared.open(site) }
        }.buttonStyle(CompanionButtonStyle(compact: true))
      }
    }
    .padding(.horizontal, 10).padding(.vertical, 8)
  }

  private func title(_ model: ModelRef, missing: Bool) -> String {
    ModelShelf.of(model.provider) == .apple ? title(model).name : TurnRunner.providerName(model.provider)
  }
}

private struct RowHover: ViewModifier {
  @State private var inside = false
  func body(content: Content) -> some View {
    content
      .background(CompanionStyle.edge.opacity(inside ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .contentShape(Rectangle())
      .onHover { inside = $0 }
  }
}
