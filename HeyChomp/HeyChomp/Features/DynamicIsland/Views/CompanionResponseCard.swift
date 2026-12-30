import AppKit
import SwiftUI

struct CompanionResponse: Identifiable, Equatable {
    enum Kind: String { case answer, screen, canvas, action, research, guidance }
    let id: UUID
    var kind: Kind
    var text: String
    var succeeded: Bool
    var speaker: LocalChatPersona
    init(id: UUID = UUID(), kind: Kind, text: String, succeeded: Bool = true, speaker: LocalChatPersona = .sig) {
        self.id = id; self.kind = kind; self.text = text; self.succeeded = succeeded
        self.speaker = speaker
    }
}

struct CompanionResponseCard: View {
    static let height: CGFloat = 164
    var needsScreenPermission = false
    var retryScreen: (() -> Void)? = nil
    var isRetryingScreen = false
    let response: CompanionResponse
    let language: String
    let speaks: Bool
    let stop: () -> Void
    let dismiss: () -> Void
    let clearContext: () -> Void
    var reviewSummary: String? = nil
    var confirmReview: (() -> Void)? = nil
    var cancelReview: (() -> Void)? = nil
    /// Na ilha o cartão é a própria ilha: sem fundo nem borda.
    var flat = false
    struct Drawing { var code: String?; var close: (() -> Void)? }
    var drawing: Drawing? = nil
    @State private var copied = false
    @Environment(\.islandPreview) private var preview
    private var english: Bool { language.hasPrefix("en") }
    private var title: String {
        if needsScreenPermission { return english ? "Screen access" : "Acesso à tela" }
        if !response.succeeded { return english ? "Let’s try again" : "Vamos tentar novamente" }
        let heading: String
        switch response.kind {
        case .answer: heading = english ? "Reply" : "Resposta"
        case .screen: heading = english ? "On your screen" : "Na sua tela"
        case .canvas: heading = english ? "Drawing" : "Desenho"
        case .action: heading = english ? "App action" : "Ação no app"
        case .research: heading = english ? "Research" : "Pesquisa"
        case .guidance: heading = english ? "Next step" : "Próximo passo"
        }
        return heading + " · " + response.speaker.title
    }
    /// Na ilha, quem responde está ali, falando de verdade só enquanto a voz toca.
    var body: some View {
        if flat {
            HStack(alignment: .center, spacing: 2) {
                IslandActor(persona: response.speaker, animation: !response.succeeded ? .failure : speaks ? .speaking : .idle, size: 92)
                card
            }.padding(.leading, 16)
        } else { card }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if !flat { AgentRingAvatar(persona: response.speaker, size: 26) }
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(CompanionStyle.ink)
                Spacer(minLength: 4)
                if speaks {
                    Button(action: stop) { Image(systemName: "stop.fill").font(.system(size: 10)) }
                        .accessibilityLabel(english ? "Stop speaking" : "Parar fala")
                }
                Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                    .accessibilityLabel(english ? "Close reply" : "Fechar resposta")
            }.buttonStyle(CompanionButtonStyle(compact: true))
            Group {
                if preview { replyContent }
                else { ScrollView { replyContent }.scrollIndicators(.hidden) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let reviewSummary {
                HStack(spacing: 8) {
                    Button(english ? "Confirm action" : "Confirmar ação") { confirmReview?() }
                        .buttonStyle(CompanionButtonStyle(primary: true, compact: true)).help(reviewSummary)
                    Button(english ? "Cancel" : "Cancelar") { cancelReview?() }
                        .buttonStyle(CompanionButtonStyle(compact: true))
                }
            }
            HStack(spacing: 12) {
                Button {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(response.text, forType: .string)
                    copied = true
                } label: { Label(copied ? (english ? "Copied" : "Copiado") : (english ? "Copy" : "Copiar"), systemImage: copied ? "checkmark" : "doc.on.doc") }
                if let code = drawing?.code {
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string) } label: { Label(english ? "Copy code" : "Copiar código", systemImage: "curlybraces") }
                }
                if let close = drawing?.close { Button(action: close) { Label(english ? "Close drawing" : "Fechar desenho", systemImage: "xmark") } }
                Spacer(minLength: 4)
                Button(action: clearContext) { Text(english ? "Clear context" : "Limpar contexto") }
            }.font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).buttonStyle(.plain)
        }.padding(16).frame(height: Self.preferredHeight(needsScreenPermission: needsScreenPermission, reviewingAction: reviewSummary != nil))
            .background { if !flat { Color.clear.modifier(WorkspaceSurface(radius: 18)) } }
            .onChange(of: response.id) { _, _ in copied = false }
    }
    static func preferredHeight(needsScreenPermission: Bool, reviewingAction: Bool) -> CGFloat {
        (needsScreenPermission ? 244 : height) + (reviewingAction ? 38 : 0)
    }
    @ViewBuilder private var replyContent: some View {
        if needsScreenPermission { ScreenPermissionHelp(language: language, retry: retryScreen, isRetrying: isRetryingScreen) }
        else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(ReplyTable.split(response.text).enumerated()), id: \.offset) { _, piece in
                    switch piece {
                    case .text(let text): Text(ReplyTable.shown(text)).font(.system(size: 13)).foregroundStyle(CompanionStyle.ink.opacity(0.9)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    case .table(let table): ReplyTableView(table: table, size: 13, ink: CompanionStyle.ink.opacity(0.9), muted: CompanionStyle.muted, line: CompanionStyle.separator, fill: CompanionStyle.surface)
                    }
                }
            }
        }
    }
}
