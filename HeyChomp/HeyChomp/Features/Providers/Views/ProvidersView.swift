import SwiftUI

/// Ajustes, aba "Modelos de IA": quais modelos o motor pode usar, as chaves e o acesso de cada agente.
struct ProvidersView: View {
  @StateObject private var model: ProvidersViewModel
  private let en: Bool

  init(model: @autoclosure @escaping () -> ProvidersViewModel, en: Bool = false) {
    self.en = en
    _model = StateObject(wrappedValue: model())
  }

  private static let levels: [AccessLevel] = [.askAlways, .readAllowed, .allowed]

  var body: some View {
    VStack(alignment: .leading, spacing: WorkspaceMetrics.sectionGap) {
      ToolGroup(title: .init(tr("Motor de agentes", "Agent engine"))) {
        ToolToggleRow(
          title: .init(tr("Usar vários modelos no chat", "Use several models in the chat")),
          status: .init(tr("Desligado, o chat usa só o modelo da Apple.", "When off, the chat only uses Apple's model.")), isOn: $model.engineOn)
      }
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: WorkspaceMetrics.sectionGap) {
          VStack(alignment: .leading, spacing: WorkspaceMetrics.sectionGap) { providers; guide; drill }
            .frame(minWidth: 460)
          access.frame(minWidth: 360, maxWidth: 420)
        }
        VStack(alignment: .leading, spacing: WorkspaceMetrics.sectionGap) { providers; guide; drill; access }
      }
    }
    .task { await model.load() }
  }

  private var providers: some View {
    ToolGroup(title: .init(tr("Provedores", "Providers"))) {
      if model.rows.isEmpty {
        Text(verbatim: tr("Procurando provedores…", "Looking for providers…")).font(.callout).foregroundStyle(CompanionStyle.muted)
      }
      ForEach(ProviderCost.allCases, id: \.self) { cost in
        let rows = model.rows.filter { ProviderCost.of($0.id) == cost }
        if !rows.isEmpty {
          Text(verbatim: Self.title(cost)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            .padding(.top, 4)
          ForEach(rows) { row in
            ProviderRowView(row: row, model: model, en: en)
            if row.id != rows.last?.id { Divider() }
          }
        }
      }
      HStack {
        Spacer()
        Button(tr("Procurar de novo", "Look again")) { Task { await model.load(again: true) } }
          .buttonStyle(CompanionButtonStyle(compact: true)).disabled(model.loading)
      }
    }
  }

  private var guide: some View {
    ToolGroup(title: .init(tr("Melhor modelo para cada trabalho", "Best model for each job"))) {
      Text(verbatim: tr("Quando você não escolhe o modelo, o Chomp segue esta lista. Ela muda sozinha: uma pesquisa por semana, ou quando você conecta um modelo novo, mais o que falha neste Mac.", "When you don't choose a model, Chomp follows this list. It updates itself: one search a week, or when you connect a new model, plus whatever fails on this Mac."))
        .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
      ForEach(model.guideRows) { row in
        Divider()
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(verbatim: ModelGuideRow.title(row.work)).font(.system(size: 13, weight: .medium))
            .frame(width: 124, alignment: .leading)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: row.model).font(.system(size: 13))
            Text(verbatim: row.reason).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 8)
          if let source = row.source {
            Link(destination: source) { Text(verbatim: tr("Fonte", "Source")).font(.system(size: 12)) }
              .help(source.host() ?? "").accessibilityLabel(Text(verbatim: tr("Fonte: \(source.host() ?? "")", "Source: \(source.host() ?? "")")))
          }
        }
      }
      Divider()
      HStack(spacing: 8) {
        Text(verbatim: guideStatus).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        if model.researching { ProgressView().controlSize(.small) }
        Button(tr("Pesquisar agora", "Search now")) { Task { await model.research() } }
          .buttonStyle(CompanionButtonStyle(compact: true)).disabled(model.researching || !model.canResearch)
      }
    }
  }

  private var drill: some View {
    ToolGroup(title: .init(tr("Quando um modelo chega ao limite", "When a model hits its limit"))) {
      HStack(spacing: 12) {
        Text(verbatim: model.rehearsing
          ? tr("Pronto. Mande uma mensagem: o primeiro modelo falha por limite e outro responde no lugar.", "Ready. Send a message: the first model fails on its limit and another one answers instead.")
          : tr("Outro modelo assume e a conversa segue. Para ver acontecer, simule o limite na sua próxima mensagem.", "Another model takes over and the conversation goes on. To see it happen, simulate the limit on your next message."))
          .font(.system(size: 12)).foregroundStyle(model.rehearsing ? CompanionStyle.ink : CompanionStyle.muted)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        Button(model.rehearsing ? tr("Cancelar", "Cancel") : tr("Simular limite", "Simulate limit")) { model.rehearseLimit() }
          .buttonStyle(CompanionButtonStyle(compact: true)).disabled(!model.engineOn)
      }
    }
  }

  private var guideStatus: String {
    if model.researching { return tr("Pesquisando na web, leva cerca de um minuto.", "Searching the web, it takes about a minute.") }
    if let problem = model.researchProblem { return problem }
    if !model.canResearch { return tr("A pesquisa usa a busca do Claude Code, que não está conectado.", "The search uses Claude Code, which isn't connected.") }
    guard let date = model.guideDate else { return tr("Ainda sem pesquisa. Por enquanto vale a lista inicial do app.", "No search yet. For now the app's starting list applies.") }
    return tr("Pesquisado em ", "Searched on ") + "\(date.formatted(.dateTime.day().month(.wide).locale(AppLanguage.locale)))."
  }

  private static func title(_ cost: ProviderCost) -> String {
    switch cost {
    case .subscription: tr("Com a sua assinatura", "With your subscription")
    case .apiKey: tr("Com chave de API, cobrados à parte", "With an API key, billed separately")
    case .appleCloud: tr("Na nuvem privada da Apple, sem custo", "In Apple's private cloud, no cost")
    case .onDevice: tr("No seu Mac, sem custo", "On your Mac, no cost")
    }
  }

  private var access: some View {
    ToolGroup(title: en ? "Agent access" : "Acesso dos agentes") {
      ForEach(Self.levels, id: \.self) { level in
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(verbatim: ProvidersViewModel.title(level, en)).font(.system(size: 13, weight: .medium))
            .frame(width: 136, alignment: .leading)
          Text(verbatim: ProvidersViewModel.explanation(level, en)).font(.system(size: 12))
            .foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
      }
      ForEach(LocalChatPersona.allCases, id: \.rawValue) { persona in
        Divider()
        HStack(spacing: 12) {
          AgentRingAvatar(persona: persona, size: 28).accessibilityHidden(true)
          Text(verbatim: persona.title).font(.system(size: 13, weight: .medium))
          Spacer(minLength: 8)
          Picker(persona.title, selection: Binding(
            get: { model.access(persona) },
            set: { level in Task { await model.setAccess(persona, level) } })
          ) {
            ForEach(Self.levels, id: \.self) { level in
              Text(verbatim: ProvidersViewModel.title(level, en)).tag(level)
            }
          }
          .labelsHidden().frame(width: 170)
        }
        if let always = model.grants[persona.rawValue], !always.isEmpty {
          HStack(alignment: .firstTextBaseline) {
            Text(verbatim: (en ? "Always allowed: " : "Sempre permitido: ") + always.map { EnginePermissionCard.toolTitle($0, english: en) }.joined(separator: ", "))
              .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(en ? "Revoke" : "Revogar") { Task { await model.revokeGrants(persona) } }
              .buttonStyle(CompanionButtonStyle(compact: true))
          }.padding(.leading, 40)
        }
      }
      if model.accessNotSaved {
        Text(verbatim: en ? "This change works now, but I couldn't save it: the previous access would return when HeyChomp reopens. Check the free space and change it again." : "A mudança vale agora, mas não consegui gravar: ao reabrir o HeyChomp, voltaria o acesso anterior. Confira o espaço livre e mude de novo.")
          .font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      }
      Text(verbatim: en ? "Spending always asks. Sending, deleting and publishing ask too, unless you choose “Always for this bot”. With “Allowed”, everyday Terminal commands run on their own; the ones that delete, publish or change accounts still ask." : "Gastar sempre pede permissão. Enviar, apagar e publicar também, a menos que você escolha “Sempre para este bot”. Em “Liberado”, comandos comuns do Terminal rodam sozinhos; os que apagam, publicam ou mexem em contas ainda perguntam.")
        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
        .background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
  }
}

private struct ProviderRowView: View {
  let row: ProviderRow
  @ObservedObject var model: ProvidersViewModel
  /// Redesenha a linha quando o idioma muda.
  let en: Bool
  @State private var key = ""
  @State private var message: String?

  /// Ferramentas com assinatura têm um padrão próprio, escolhido na conta.
  private var accountDefault: Bool { ProviderCost.of(row.id) == .subscription }
  private func name(_ model: String) -> String {
    ModelName.title(ModelRef(provider: row.id, model: model, account: nil))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: row.title).font(.system(size: 13, weight: .medium))
          HStack(spacing: 6) {
            Circle().fill(row.state == ProvidersViewModel.state(.ready) ? CompanionStyle.accent : CompanionStyle.controlStroke)
              .frame(width: 7, height: 7).accessibilityHidden(true)
            Text(verbatim: row.state).font(.caption).foregroundStyle(CompanionStyle.muted)
          }
        }
        Spacer(minLength: 8)
        if !row.models.isEmpty {
          Picker(tr("Modelo padrão", "Default model"), selection: Binding(
            get: { row.defaultModel ?? (row.needsKey || accountDefault ? "" : row.models[0]) },
            set: { value in
              guard !value.isEmpty || accountDefault else { return }
              Task { await model.setDefaultModel(row.id, value) }
            })
          ) {
            // API paga: nenhum modelo é escolhido pelo app.
            if accountDefault { Text(verbatim: tr("Padrão da conta", "Account default")).tag("") }
            if row.needsKey, row.defaultModel == nil { Text(verbatim: tr("Escolher", "Choose")).tag("") }
            // O modelo salvo pode ter saído da lista do provedor: continua visível.
            if let saved = row.defaultModel, !row.models.contains(saved) { Text(verbatim: name(saved)).tag(saved) }
            ForEach(row.models, id: \.self) { Text(verbatim: name($0)).tag($0) }
          }
          .labelsHidden().frame(maxWidth: 220, alignment: .trailing)
        }
        if model.signingIn == row.id {
          ProgressView().controlSize(.small).accessibilityLabel(tr("Aguardando o navegador", "Waiting for the browser"))
          Button(tr("Cancelar", "Cancel")) { model.cancelSignIn() }.buttonStyle(CompanionButtonStyle(compact: true))
        } else if row.canSignIn {
          Button(tr("Entrar", "Sign in")) { Task { await model.signIn(row.id) } }
            .buttonStyle(CompanionButtonStyle(compact: true)).disabled(model.signingIn != nil)
            .accessibilityLabel(tr("Entrar em \(row.title)", "Sign in to \(row.title)"))
        }
        Toggle(tr("Ativar", "Turn on"), isOn: Binding(
          get: { row.enabled }, set: { on in Task { await model.setEnabled(row.id, on) } }))
          .labelsHidden().toggleStyle(WorkspaceSwitchStyle())
          .accessibilityLabel(tr("Ativar \(row.title)", "Turn on \(row.title)"))
      }
      if model.signingIn == row.id {
        Text(verbatim: tr("Termine de entrar no navegador. O app não vê a sua senha.", "Finish signing in in the browser. The app never sees your password."))
          .font(.caption).foregroundStyle(CompanionStyle.muted)
      } else if let notice = model.signInMessage[row.id] {
        Text(verbatim: notice).font(.caption).foregroundStyle(CompanionStyle.muted)
      }
      if row.needsKey {
        HStack(spacing: 8) {
          SecureField(row.hasKey ? tr("Chave salva. Cole outra para trocar", "Key saved. Paste another to replace it") : tr("Chave de API", "API key"), text: $key)
            .textFieldStyle(.roundedBorder).onSubmit(save)
          Button(tr("Salvar", "Save"), action: save).buttonStyle(CompanionButtonStyle(compact: true))
          if row.hasKey {
            Button(tr("Remover", "Remove")) { Task { message = await model.removeKey(row.id) } }
              .buttonStyle(CompanionButtonStyle(compact: true))
          }
        }
        if let message { Text(verbatim: message).font(.caption).foregroundStyle(CompanionStyle.muted) }
      }
    }
  }

  /// O campo é limpo sempre, com ou sem erro: a chave não fica na tela.
  private func save() {
    let typed = key
    key = ""
    Task { message = await model.saveKey(row.id, typed) }
  }
}
