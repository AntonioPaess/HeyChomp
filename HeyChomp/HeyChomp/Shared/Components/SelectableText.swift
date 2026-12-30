import AppKit
import SwiftUI

/// Texto de mensagem que o mouse seleciona de verdade, de um parágrafo a outro. O `textSelection` do
/// SwiftUI não respondia dentro da conversa e nunca passa de um `Text` para o seguinte.
struct SelectableText: NSViewRepresentable {
    let text: NSAttributedString
    /// Muda quando o texto ou as cores mudam: sem isso, cada atualização da tela apagaria a seleção.
    let key: String
    /// A mensagem inteira, para o menu do botão direito.
    var whole: String?
    var en = false
    /// Ocupa a largura toda; senão, só a do texto, como num balão.
    var fills = true

    func makeNSView(context: Context) -> SelectableTextView { SelectableTextView.make() }
    func updateNSView(_ view: SelectableTextView, context: Context) {
        view.whole = whole; view.en = en
        guard view.key != key else { return }
        view.key = key; view.sizes = [:]
        view.textStorage?.setAttributedString(text)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SelectableTextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max($0, 24) : 10_000 } ?? 10_000
        let used = nsView.size(for: width)
        return CGSize(width: fills && width < 10_000 ? width : min(width, used.width), height: used.height)
    }
}

final class SelectableTextView: NSTextView, NSTextViewDelegate {
    var key: String?
    var whole: String?
    var en = false
    /// Mede sem mexer no que está na tela.
    private let ruler = NSLayoutManager(), room = NSTextContainer()

    static func make() -> SelectableTextView {
        let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer()
        storage.addLayoutManager(layout); layout.addTextContainer(container)
        container.widthTracksTextView = true; container.lineFragmentPadding = 0
        let view = SelectableTextView(frame: .zero, textContainer: container)
        view.room.lineFragmentPadding = 0; view.ruler.addTextContainer(view.room); storage.addLayoutManager(view.ruler)
        view.isEditable = false; view.isSelectable = true; view.drawsBackground = false
        view.textContainerInset = .zero; view.isVerticallyResizable = false; view.isHorizontallyResizable = false
        view.linkTextAttributes = [.foregroundColor: NSColor(CompanionStyle.accentInk), .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        view.delegate = view
        return view
    }
    /// O SwiftUI pergunta o tamanho muitas vezes por atualização, e refazer as linhas a cada vez prendia a conversa longa.
    var sizes: [CGFloat: CGSize] = [:]
    func size(for width: CGFloat) -> CGSize {
        if let known = sizes[width] { return known }
        let size = measure(width)
        if sizes.count > 12 { sizes = [:] }
        sizes[width] = size
        return size
    }
    private func measure(_ width: CGFloat) -> CGSize {
        room.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        ruler.ensureLayout(for: room)
        let used = ruler.usedRect(for: room)
        return CGSize(width: ceil(used.width), height: ceil(used.height))
    }

    // Só o texto: a cor clara do tema escuro não vai junto para outro app.
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resignFirstResponder() -> Bool { setSelectedRange(NSRange(location: 0, length: 0)); return super.resignFirstResponder() }
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if let url = link as? URL, ["https", "http"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
        return true
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        if selectedRange().length > 0 { menu.addItem(withTitle: en ? "Copy selection" : "Copiar o trecho", action: #selector(copy(_:)), keyEquivalent: "").target = self }
        if whole != nil { menu.addItem(withTitle: en ? "Copy message" : "Copiar a mensagem", action: #selector(copyWhole), keyEquivalent: "").target = self }
        menu.addItem(withTitle: en ? "Select all" : "Selecionar tudo", action: #selector(pickAll), keyEquivalent: "").target = self
        return menu
    }
    @objc private func copyWhole() { if let whole { MessageCopy.put(whole) } }
    @objc private func pickAll() { window?.makeFirstResponder(self); selectAll(nil) }
}

/// Escreve os blocos de texto de uma resposta num texto só.
enum MessageInk {
    static func plain(_ text: String, size: CGFloat, ink: Color, spacing: CGFloat = 3) -> NSAttributedString {
        let style = NSMutableParagraphStyle(); style.lineSpacing = spacing
        return NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor(ink), .paragraphStyle: style])
    }
    /// `nil` para código, tabela e linha, que têm desenho próprio.
    static func block(_ block: AgentMarkdownBlock, ink: Color) -> NSAttributedString? {
        let style = NSMutableParagraphStyle(); style.paragraphSpacing = 6
        switch block {
        case .heading(let level, let text): return inline(text, .systemFont(ofSize: level <= 2 ? 14 : 13, weight: level <= 2 ? .bold : .semibold), ink, style)
        case .paragraph(let text): return inline(text, .systemFont(ofSize: 12.5), ink.opacity(0.88), style)
        case .quote(let text):
            let bar = NSTextBlock()
            bar.setWidth(2, type: .absoluteValueType, for: .border, edge: .minX); bar.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minX)
            bar.setBorderColor(NSColor(CompanionStyle.muted), for: .minX); style.textBlocks = [bar]
            return inline(text, .systemFont(ofSize: 12.5), ink.opacity(0.72), style)
        case .listItem(let prefix, let text, let indent):
            let start = CGFloat(indent) * 12, body = start + (prefix.count > 2 ? 26 : 16)
            style.firstLineHeadIndent = start; style.headIndent = body; style.tabStops = [NSTextTab(textAlignment: .left, location: body)]
            let line = NSMutableAttributedString(string: prefix + "\t", attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor(CompanionStyle.muted), .paragraphStyle: style])
            line.append(inline(text, .systemFont(ofSize: 12.5), ink.opacity(0.88), style))
            return line
        case .codeBlock, .table, .rule: return nil
        }
    }
    static func join(_ parts: [NSAttributedString]) -> NSAttributedString {
        let all = NSMutableAttributedString()
        for (index, part) in parts.enumerated() {
            all.append(part)
            // A quebra leva o estilo do parágrafo que ela fecha.
            if index < parts.count - 1, part.length > 0 { all.append(NSAttributedString(string: "\n", attributes: part.attributes(at: part.length - 1, effectiveRange: nil).filter { $0.key != .link })) }
        }
        return all
    }
    private static func inline(_ text: String, _ font: NSFont, _ ink: Color, _ style: NSParagraphStyle) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        let source = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let result = NSMutableAttributedString()
        for run in source.runs {
            let intent = run.inlinePresentationIntent ?? []
            var face = intent.contains(.code) ? NSFont.monospacedSystemFont(ofSize: font.pointSize - 0.5, weight: .regular) : font
            if intent.contains(.stronglyEmphasized) { face = NSFontManager.shared.convert(face, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { face = NSFontManager.shared.convert(face, toHaveTrait: .italicFontMask) }
            var look: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: NSColor(ink), .paragraphStyle: style]
            if intent.contains(.strikethrough) { look[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { look[.link] = link; look[.foregroundColor] = NSColor(CompanionStyle.accentInk) }
            result.append(NSAttributedString(string: String(source[run.range].characters), attributes: look))
        }
        return result
    }
}

enum MessageCopy {
    static func put(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

/// Lê uma mensagem em voz alta quando a pessoa pede, com a voz já escolhida em Ajustes.
@MainActor final class ReadAloud: ObservableObject {
    static let shared = ReadAloud()
    @Published private(set) var playing: String?
    private var watch: Task<Void, Never>?
    private let voiceProvider: @MainActor () -> (any SigVoiceSynthesizing)?
    private var voice: (any SigVoiceSynthesizing)? { voiceProvider() }
    var isOn: Bool { voice?.configuration.normalized.enabled == true }

    init(voice: @escaping @MainActor () -> (any SigVoiceSynthesizing)? = { SpatialAssistantCoordinator.activeInstance?.overlay.voiceSynthesizer }) {
        self.voiceProvider = voice
    }

    static func usesOnlineVoice(_ config: SigVoiceConfiguration) -> Bool {
        let id = config.normalized.voiceIdentifier
        return id == SigVoiceCatalog.antonio || id?.localizedCaseInsensitiveContains("online") == true
    }

    static func isPrivateSource(_ source: String?) -> Bool {
        guard let raw = source?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return false }
        let names = ["Ollama", "LM Studio", "Apple Private Cloud", "Apple no aparelho", "Apple on device"]
        return names.contains { raw.localizedCaseInsensitiveContains($0) }
    }

    static func isPublicSource(_ source: String?) -> Bool {
        guard let raw = source?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              !isPrivateSource(raw) else { return false }
        let publicNames = ["Codex", "Claude Code", "Antigravity", "Gemini", "Grok", "Cursor", "OpenCode", "OpenAI", "Anthropic", "Google", "xAI", "OpenRouter"]
        return publicNames.contains { name in
            raw == name || raw.hasPrefix(name + " (") || raw.hasPrefix(name + ",")
        }
    }

    /// Só libera para voz online quando a própria resposta foi classificada como segura (`stays == false`)
    /// e tem origem comprovadamente externa. Saúde, resposta privada ou origem incerta nunca vão para a voz online.
    static func allowsOnlineSpeech(stays: Bool?, source: String?, currentPrivate: Bool = false) -> Bool {
        guard stays == false, !currentPrivate else { return false }
        return isPublicSource(source)
    }

    static func reader(for message: LocalChatMessage, persona: LocalChatPersona, conversationIsPrivate: Bool) -> LocalChatPersona? {
        guard message.role == .assistant,
              allowsOnlineSpeech(stays: message.stays, source: message.answeredBy, currentPrivate: conversationIsPrivate) else { return nil }
        return persona
    }

    static func reader(for message: GroupMessage, botModel: ModelRef?, botExists: Bool) -> LocalChatPersona? {
        switch message.author {
        case .you: return nil
        case .team(let person):
            return allowsOnlineSpeech(stays: message.stays, source: message.by) ? person : nil
        case .bot:
            let botPrivate = botModel.map { ModelRouter.privateProviders.contains($0.provider) } ?? false
            guard botExists,
                  allowsOnlineSpeech(stays: message.stays, source: message.by, currentPrivate: botPrivate) else { return nil }
            return .sig
        }
    }

    func toggle(_ id: String, _ text: String, by persona: LocalChatPersona, en: Bool, allowsOnline: Bool = false) {
        let same = playing == id
        stop()
        guard !same, let voice else { return }
        let config = voice.configuration.normalized
        guard config.enabled else { return }
        if Self.usesOnlineVoice(config) && !allowsOnline { return }
        let words = SpatialAssistantCoordinator.spokenReply(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        voice.speaker = persona
        voice.speak(words, language: en ? "en-US" : "pt-BR")
        playing = id
        // Outra fala do app toma a vez: aí esta já não é a que está tocando.
        watch = Task { [weak self] in
            while !Task.isCancelled, voice.isSpeaking || voice.isPreparingAudio, voice.lastSpokenText == words { try? await Task.sleep(for: .milliseconds(300)) }
            if !Task.isCancelled { self?.playing = nil }
        }
    }
    func stop() {
        guard playing != nil else { return }
        watch?.cancel(); playing = nil; voice?.stop()
    }
}

/// A linha discreta embaixo de cada mensagem: copiar, continuar em outra conversa, salvar, ouvir e a hora.
struct MessageBar<Extra: View>: View {
    let id: String
    let text: String
    var date: Date?
    var note: String?
    /// De quem é a voz; `nil` esconde o Ouvir.
    var reader: LocalChatPersona?
    var fork: (() -> Void)?
    @ViewBuilder var extra: Extra
    @ObservedObject private var aloud = ReadAloud.shared
    @State private var copied = false
    @Environment(\.locale) private var locale
    private var en: Bool { locale.language.languageCode?.identifier == "en" }

    var body: some View {
        HStack(spacing: 2) {
            Button {
                MessageCopy.put(text); copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            } label: { MessageBarIcon(symbol: copied ? "checkmark" : "doc.on.doc", lit: copied) }
                .help(en ? "Copy message" : "Copiar a mensagem").accessibilityLabel(copied ? (en ? "Copied" : "Copiado") : en ? "Copy message" : "Copiar a mensagem")
            if let fork {
                Button(action: fork) { MessageBarIcon(symbol: "arrow.triangle.branch") }
                    .help(en ? "Continue from here in a new conversation" : "Continuar daqui em outra conversa").accessibilityLabel(en ? "Continue from here in a new conversation" : "Continuar daqui em outra conversa")
            }
            extra
            if let reader, aloud.isOn {
                let on = aloud.playing == id
                Button { aloud.toggle(id, text, by: reader, en: en, allowsOnline: true) } label: { MessageBarIcon(symbol: on ? "stop.fill" : "speaker.wave.2", lit: on) }
                    .help(on ? (en ? "Stop reading" : "Parar de ler") : en ? "Read aloud" : "Ouvir a mensagem").accessibilityLabel(on ? (en ? "Stop reading" : "Parar de ler") : en ? "Read aloud" : "Ouvir a mensagem")
            }
            let line = [date.map { ProjectsPage.when($0, en) }, note].compactMap { $0 }.joined(separator: " · ")
            if !line.isEmpty { Text(verbatim: line).font(.system(size: 11)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1).padding(.horizontal, 6).help(date?.formatted(date: .long, time: .shortened) ?? "") }
        }.buttonStyle(.plain)
    }
}
extension MessageBar where Extra == EmptyView {
    init(id: String, text: String, date: Date? = nil, note: String? = nil, reader: LocalChatPersona? = nil, fork: (() -> Void)? = nil) {
        self.init(id: id, text: text, date: date, note: note, reader: reader, fork: fork) { EmptyView() }
    }
}
struct MessageBarIcon: View {
    let symbol: String
    var lit = false
    @State private var over = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(lit ? CompanionStyle.accentInk : over ? CompanionStyle.ink : CompanionStyle.muted)
            .frame(width: 28, height: 26).background(CompanionStyle.edge.opacity(over ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle()).onHover { over = $0 }
    }
}

/// O que a pessoa escreveu, dentro do balão dela.
struct OwnWords: View {
    let text: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale
    @Environment(\.islandPreview) private var preview
    var body: some View {
        if preview { Text(verbatim: text).font(.system(size: 14)).foregroundStyle(CompanionStyle.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
        else { SelectableText(text: MessageInk.plain(text, size: 14, ink: CompanionStyle.ink), key: "\(scheme)|\(text)", whole: text, en: locale.language.languageCode?.identifier == "en", fills: false) }
    }
}
