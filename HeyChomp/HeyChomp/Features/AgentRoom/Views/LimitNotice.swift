import SwiftUI

/// Aviso de limite perto do fim, com a escolha da IA que assume quando ele acabar.
struct LimitNotice: View {
  @ObservedObject var chat: LocalChatViewModel
  @ObservedObject var host: EngineHost
  let conversation: LocalChatConversation
  let en: Bool
  @EnvironmentObject private var codex: CodexUsageViewModel
  @EnvironmentObject private var usage: AIUsageViewModel
  @AppStorage("engine.limitNoticeHidden") private var hidden = ""

  private var warning: LimitWarning? {
    let choice = chat.engineChoice[conversation.id], answered = conversation.messages.last { $0.answeredBy != nil }?.answeredBy
    let using = LimitWarning.provider(choice: choice, answeredBy: answered)
    let now = Date.now
    guard let found = LimitWarning.current(usage.limitReadings(codex: codex), using: using, model: LimitWarning.model(choice: choice, answeredBy: answered), now: now),
      !hidden.split(separator: ",").contains(Substring(found.key(now: now)))
    else { return nil }
    return found
  }

  var body: some View {
    if let warning {
      LimitNoticeBar(
        warning: warning, next: host.settings.afterLimit?[warning.provider], models: chat.engineModels,
        unavailable: chat.unavailableModels, en: en,
        choose: { model in Task { await host.setAfterLimit(model, for: warning.provider) } },
        close: { hidden = (hidden.split(separator: ",").suffix(7) + [Substring(warning.key(now: .now))]).joined(separator: ",") })
    }
  }
}

struct LimitNoticeBar: View {
  let warning: LimitWarning
  let next: ModelRef?
  let models: [ModelRef]
  let unavailable: [UnavailableModel]
  let en: Bool
  let choose: (ModelRef?) -> Void
  let close: () -> Void
  @State private var open = false

  private var button: String {
    guard let next else { return en ? "Choose the next AI" : "Escolher a próxima IA" }
    return (en ? "Then: " : "Depois: ") + EngineModelPicker.title(next).prefix(28)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    HStack(spacing: 10) {
      Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 14))
        .foregroundStyle(CompanionStyle.muted).accessibilityHidden(true)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) { title; renewal }
        title
        Text(verbatim: warning.short(en)).font(.system(size: 13)).lineLimit(1)
      }
      Spacer(minLength: 6)
      Button { open.toggle() } label: {
        Text(verbatim: button).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
          .padding(.horizontal, 12).frame(height: 30)
          .background(CompanionStyle.edge.opacity(open ? 0.18 : 0.11), in: SoftRect()).contentShape(SoftRect())
      }
      .buttonStyle(PressScale()).fixedSize()
      .help(en ? "Which AI takes over when this limit runs out" : "Qual IA assume quando este limite acabar")
      .popover(isPresented: $open, arrowEdge: .top) {
        // Outro modelo da mesma conta acabaria junto.
        EngineModelPanel(
          choice: next, models: models.filter { $0.provider != warning.provider },
          unavailable: unavailable.filter { $0.provider != warning.provider }, en: en
        ) { choose($0); open = false }
      }
      Button(action: close) {
        Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).frame(width: 26, height: 30).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(en ? "Dismiss" : "Fechar aviso")
    }
    .foregroundStyle(CompanionStyle.ink)
    .padding(.leading, 14).padding(.trailing, 6).frame(height: 44)
    .background(CompanionStyle.surface, in: shape)
    .overlay { shape.strokeBorder(CompanionStyle.separator, lineWidth: 1) }
    .frame(maxWidth: WorkspaceMetrics.chatWidth).frame(maxWidth: .infinity)
  }

  private var title: some View { Text(verbatim: warning.title(en)).font(.system(size: 13)).lineLimit(1).fixedSize() }
  @ViewBuilder private var renewal: some View {
    if let text = warning.renewal(en, now: .now) {
      Text(verbatim: text).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1).fixedSize()
    }
  }
}

extension AIUsageViewModel {
  /// As leituras reais de limite das três contas, no formato do aviso.
  func limitReadings(codex: CodexUsageViewModel) -> [LimitWarning.Reading] {
    var result: [LimitWarning.Reading] = []
    if codex.enabled, let bucket = codex.bucket, let readAt = codex.updatedAt {
      result += [bucket.primary, bucket.secondary].compactMap { $0 }.compactMap { window in
        window.usedPercent.map { .init(provider: .codex, used: $0, minutes: window.windowDurationMins, resets: window.resetDate, readAt: readAt) }
      }
    }
    func add(_ report: ClaudeLimitsReport?, _ provider: ProviderID) {
      guard let report else { return }
      // O Antigravity tem uma cota para o Gemini e outra para Claude e GPT.
      let grouped = report.source == LiveLimits.antigravitySource
      result += (grouped ? report.scoped ?? [] : [report.primary, report.secondary].compactMap { $0 }).map { window in
        .init(
          provider: provider, used: window.usedPercent, minutes: window.durationKnown == false ? nil : window.windowDurationMins,
          resets: window.window.resetDate, readAt: report.capturedAt, group: grouped ? window.scope?.components(separatedBy: " · ").first : nil)
      }
    }
    add(effectiveClaudeReport, .claudeCode)
    add(effectiveAntigravityReport, .antigravity)
    return result
  }
}
