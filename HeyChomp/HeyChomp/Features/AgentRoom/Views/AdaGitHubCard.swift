import SwiftUI

/// Conexão da Ada com o GitHub, na página dela.
struct AdaGitHubCard: View {
  @ObservedObject var model: AdaGitHubViewModel
  let en: Bool
  @State private var usesToken = false

  var body: some View {
    ToolGroup(title: "GitHub") {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: title).font(.system(size: 13, weight: .medium))
          Text(verbatim: en ? "Ada reads repositories, code, issues and pull requests. She changes nothing there." : "A Ada lê repositórios, código, issues e pull requests. Não muda nada lá.")
            .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 8)
        if model.busy { ProgressView().controlSize(.small) }
        if model.status.connected {
          Button(en ? "Disconnect" : "Desconectar") { Task { await model.disconnect() } }
            .buttonStyle(CompanionButtonStyle(compact: true)).disabled(model.busy)
        } else {
          if model.hasAccount {
            Button(en ? "Use a token" : "Usar um token") { usesToken = true }
              .buttonStyle(CompanionButtonStyle(compact: true)).disabled(model.busy)
          }
          Button(en ? "Connect GitHub" : "Conectar GitHub") {
            if model.hasAccount { Task { await model.connectAccount() } } else { usesToken = true }
          }
          .buttonStyle(CompanionButtonStyle(primary: true, compact: true)).disabled(model.busy || model.isIsolated)
        }
      }
      if let problem { Text(verbatim: problem).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
    }
    .task { await model.restore() }
    .sheet(isPresented: $usesToken) {
      VStack(alignment: .trailing, spacing: 0) {
        AdaGitHubConnectionView(model: model)
        Button(en ? "Close" : "Fechar") { usesToken = false }.buttonStyle(CompanionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction).padding([.trailing, .bottom], 20)
      }
    }
  }

  private var title: String {
    if model.status.connected { return (en ? "Connected as " : "Conectado como ") + (model.status.login ?? "GitHub") }
    return en ? "Not connected" : "Não conectado"
  }
  private var problem: String? {
    guard let error = model.error else { return nil }
    if error == AdaGitHubViewModel.accountProblem { return en ? "Sign in to GitHub on this Mac or use a token." : error }
    return en ? error : "Não deu para falar com o GitHub. Confira a internet e a conta, e tente de novo."
  }
}
