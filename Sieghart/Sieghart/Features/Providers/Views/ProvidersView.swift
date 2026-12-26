import SwiftUI

/// Tela Provedores: quais modelos o motor pode usar, as chaves e o acesso de cada agente.
struct ProvidersView: View {
  @StateObject private var model: ProvidersViewModel

  init(model: @autoclosure @escaping () -> ProvidersViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    VStack(alignment: .leading, spacing: WorkspaceMetrics.sectionGap) {
      ToolGroup(title: "Motor de agentes") {
        ToolToggleRow(
          title: "Usar o motor de agentes no chat",
          status: "Desligado, o chat usa só o modelo da Apple, como antes.", isOn: $model.engineOn)
      }
      ToolGroup(title: "Provedores") {
        if model.rows.isEmpty {
          Text(verbatim: "Procurando provedores…").font(.callout).foregroundStyle(CompanionStyle.muted)
        }
        ForEach(model.rows) { row in
          ProviderRowView(row: row, model: model)
          if row.id != model.rows.last?.id { Divider() }
        }
        HStack {
          Spacer()
          Button("Procurar de novo") { Task { await model.load() } }
            .buttonStyle(CompanionButtonStyle(compact: true)).disabled(model.loading)
        }
      }
      ToolGroup(title: "Acesso dos agentes") {
        ForEach(LocalChatPersona.allCases, id: \.rawValue) { persona in
          HStack {
            Text(verbatim: persona.title).font(.system(size: 13, weight: .medium))
            Spacer()
            Picker(persona.title, selection: Binding(
              get: { model.access(persona) },
              set: { level in Task { await model.setAccess(persona, level) } })
            ) {
              ForEach([AccessLevel.askAlways, .readAllowed, .allowed], id: \.self) { level in
                Text(verbatim: ProvidersViewModel.title(level)).tag(level)
              }
            }
            .labelsHidden().frame(width: 190)
          }
          if let always = model.grants[persona.rawValue], !always.isEmpty {
            HStack(alignment: .firstTextBaseline) {
              Text(verbatim: "Sempre permitido: " + always.joined(separator: ", "))
                .font(.caption).foregroundStyle(CompanionStyle.muted)
              Spacer()
              Button("Revogar") { Task { await model.revokeGrants(persona) } }
                .buttonStyle(CompanionButtonStyle(compact: true))
            }
          }
        }
        Text(verbatim: "Gastos sempre pedem permissão, em qualquer nível.")
          .font(.caption).foregroundStyle(CompanionStyle.muted)
      }
    }
    .task { await model.load() }
  }
}

private struct ProviderRowView: View {
  let row: ProviderRow
  @ObservedObject var model: ProvidersViewModel
  @State private var key = ""
  @State private var message: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: row.title).font(.system(size: 13, weight: .medium))
          Text(verbatim: row.state).font(.caption).foregroundStyle(CompanionStyle.muted)
        }
        Spacer(minLength: 8)
        if !row.models.isEmpty {
          Picker("Modelo padrão", selection: Binding(
            get: { row.defaultModel ?? (row.needsKey ? "" : row.models[0]) },
            set: { value in
              guard !value.isEmpty else { return }
              Task { await model.setDefaultModel(row.id, value) }
            })
          ) {
            // API paga: nenhum modelo é escolhido pelo app.
            if row.needsKey, row.defaultModel == nil { Text(verbatim: "Escolher").tag("") }
            // O modelo salvo pode ter saído da lista do provedor: continua visível.
            if let saved = row.defaultModel, !row.models.contains(saved) { Text(verbatim: saved).tag(saved) }
            ForEach(row.models, id: \.self) { Text(verbatim: $0).tag($0) }
          }
          .labelsHidden().frame(maxWidth: 220)
        }
        Toggle("Ativar", isOn: Binding(
          get: { row.enabled }, set: { on in Task { await model.setEnabled(row.id, on) } }))
          .labelsHidden().toggleStyle(WorkspaceSwitchStyle())
          .accessibilityLabel("Ativar \(row.title)")
      }
      if row.needsKey {
        HStack(spacing: 8) {
          SecureField(row.hasKey ? "Chave salva. Cole outra para trocar" : "Chave de API", text: $key)
            .textFieldStyle(.roundedBorder).onSubmit(save)
          Button("Salvar", action: save).buttonStyle(CompanionButtonStyle(compact: true))
          if row.hasKey {
            Button("Remover") { Task { message = await model.removeKey(row.id) } }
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
