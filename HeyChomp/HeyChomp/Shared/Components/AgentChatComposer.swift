import AppKit
import SwiftUI

// Native single-line field matching Coucou's PromptView. Every edit updates the
// draft; Return and the adjacent button use the same send action.
/// Teclas que uma lista aberta acima do campo pode tomar para si.
enum ComposerKey { case up, down, pick, close }

/// Acesso ao campo em foco, para trocar um trecho sem perder o cursor nem o desfazer.
@MainActor final class ComposerPilot {
    fileprivate(set) weak var field: AgentChatEditor?
    func replace(_ range: NSRange, with text: String) { field?.replace(range, with: text) }
}

struct AgentChatComposer: NSViewRepresentable {
    @Binding var text: String
    var focusID: String?
    var placeholder = "Ask me anything…"
    var pilot: ComposerPilot?
    var caret: (Int) -> Void = { _ in }
    var key: (ComposerKey) -> Bool = { _ in false }
    var paste: ([PastedAttachment]) -> Void = { _ in }
    var submit: () -> Void
    private func connect(_ field: AgentChatEditor) {
        field.changed = { text = $0 }; field.submit = submit
        field.caret = caret; field.key = key; field.pasted = paste; pilot?.field = field
    }
    func makeNSView(context: Context) -> ComposerScrollView {
        let box = ComposerScrollView()
        connect(box.field)
        return box
    }
    func updateNSView(_ box: ComposerScrollView, context: Context) {
        let field = box.field
        connect(field)
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        field.update(text: text, focusID: focusID)
    }
    /// Cresce com o texto (ditado longo) até um limite; depois rola dentro da caixa.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ComposerScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        // O widget oferece menos que o limite; abaixo de três linhas a caixa não encolhe.
        let offered = max(proposal.height ?? .infinity, 52)
        return CGSize(width: width, height: min(nsView.field.height(for: width, text: text), offered))
    }
}
/// A caixa que rola: o campo tem a altura do texto inteiro e ela mostra só um pedaço.
final class ComposerScrollView: NSScrollView {
    let field = AgentChatEditor()
    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false; borderType = .noBorder; focusRingType = .none
        automaticallyAdjustsContentInsets = false
        hasVerticalScroller = true; hasHorizontalScroller = false
        // Barra por cima do texto: não tira largura, então a linha não quebra em outro lugar.
        scrollerStyle = .overlay; autohidesScrollers = true
        horizontalScrollElasticity = .none
        documentView = field
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func tile() {
        // O sistema troca o estilo quando se conecta um mouse.
        if scrollerStyle != .overlay { scrollerStyle = .overlay }
        super.tile(); fit()
    }
    func fit() {
        let area = contentView.bounds.size
        guard area.width > 0 else { return }
        let size = NSSize(width: area.width, height: max(area.height, field.fullHeight(for: area.width)))
        if field.frame.size != size { field.setFrameSize(size); reflectScrolledClipView(contentView) }
    }
    /// Sem isto, só de existir o scrollWheel abaixo o macOS ignora a roda do mouse e o texto longo não anda.
    override class var isCompatibleWithResponsiveScrolling: Bool { true }
    /// Texto que cabe não prende a rolagem da conversa.
    override func scrollWheel(with event: NSEvent) {
        if field.frame.height > contentView.bounds.height + 0.5 { super.scrollWheel(with: event) }
        else { nextResponder?.scrollWheel(with: event) }
    }
}
final class AgentChatEditor: NSTextField, NSTextFieldDelegate {
    var changed: ((String) -> Void)?
    var submit: (() -> Void)?
    var caret: ((Int) -> Void)?
    var key: ((ComposerKey) -> Bool)?
    var pasted: (([PastedAttachment]) -> Void)?
    private var lastFocusID: String?
    private var lastBoundText: String?
    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self; isEditable = true; isSelectable = true
        isBordered = false; drawsBackground = false; focusRingType = .none
        font = .systemFont(ofSize: 13); textColor = .labelColor
        usesSingleLineMode = false; lineBreakMode = .byWordWrapping; maximumNumberOfLines = 0
        cell?.wraps = true; cell?.isScrollable = false
        target = self; action = #selector(sendDraft)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionMoved), name: NSTextView.didChangeSelectionNotification, object: nil)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    static let heights: ClosedRange<CGFloat> = 18...160
    func height(for width: CGFloat, text: String) -> CGFloat {
        min(max(needed(for: width, text: text), Self.heights.lowerBound), Self.heights.upperBound)
    }
    /// A altura do texto inteiro, sem o limite da caixa.
    func fullHeight(for width: CGFloat) -> CGFloat { needed(for: width, text: currentDraft) }
    private func needed(for width: CGFloat, text: String) -> CGFloat {
        // Uma quebra no fim precisa contar a linha vazia onde o cursor está.
        let probe = NSTextFieldCell(textCell: text.isEmpty || text.hasSuffix("\n") ? text + " " : text)
        probe.font = font; probe.wraps = true; probe.isScrollable = false
        return ceil(probe.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func update(text: String, focusID: String?) {
        // The field editor owns uncommitted text while the panel is focused.
        // Comparing against stringValue can overwrite an edit or IME input on
        // an unrelated SwiftUI refresh before AppKit commits the cell value.
        if lastBoundText != text || lastFocusID != focusID {
            if currentDraft != text { replaceDraft(with: text) }
            lastBoundText = text
        }
        if lastFocusID != focusID { lastFocusID = focusID; requestFocus() }
    }
    /// Ditado e outros textos que chegam por fora: quem estava no fim continua vendo o fim.
    private func replaceDraft(with text: String) {
        let atEnd = currentEditor().map { NSMaxRange($0.selectedRange) == ($0.string as NSString).length } ?? (visibleRect.maxY >= bounds.maxY - 1)
        stringValue = text
        if atEnd, let editor = currentEditor() { editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0) }
        follow()
        if atEnd, currentEditor() == nil { scrollToVisible(NSRect(x: 0, y: bounds.maxY - 1, width: 1, height: 1)) }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); requestFocus() }
    private func requestFocus() {
        guard lastFocusID != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, window.isKeyWindow else { return }
            window.makeFirstResponder(self)
            // Keep the caret after any text already typed (type-to-chat), instead of selecting it.
            if let editor = self.currentEditor() { editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0) }
        }
    }
    private var currentDraft: String { currentEditor()?.string ?? stringValue }
    func controlTextDidChange(_ notification: Notification) { changed?(currentDraft); reportCaret(); follow() }
    private func reportCaret() { if let editor = currentEditor() { caret?(editor.selectedRange.location) } }
    func textViewDidChangeSelection(_ notification: Notification) { reportCaret() }
    @objc private func selectionMoved(_ notification: Notification) {
        if let editor = currentEditor(), notification.object as? NSText === editor { follow() }
    }
    private var lastSelection = NSRange(location: 0, length: 0)
    /// Ajusta a altura ao texto e mantém à vista a ponta da seleção que se moveu.
    private func follow() {
        guard let box = enclosingScrollView as? ComposerScrollView else { return }
        box.fit()
        guard let editor = currentEditor() else { return }
        let now = editor.selectedRange, old = lastSelection, whole = editor.string as NSString
        lastSelection = now
        // Selecionar tudo não tira a pessoa de onde ela estava lendo.
        if now.length > 0, now.length == whole.length { return }
        let edge = now.location != old.location && NSMaxRange(now) == NSMaxRange(old) ? now.location : NSMaxRange(now)
        // O firstRect do sistema só vale para o que já está à vista, então a linha sai da altura do texto até
        // o cursor. A palavra vai inteira, porque é ela que decide a quebra; um endereço comprido quebra no meio.
        let rest = whole.rangeOfCharacter(from: .whitespacesAndNewlines, range: NSRange(location: edge, length: whole.length - edge))
        let end = rest.location == NSNotFound ? whole.length : rest.location
        let bottom = needed(for: bounds.width, text: whole.substring(to: end - edge <= 40 ? end : edge))
        let line = needed(for: bounds.width, text: "")
        scrollToVisible(NSRect(x: 0, y: bottom - line, width: 1, height: line))
    }
    func replace(_ range: NSRange, with text: String) {
        if currentEditor() == nil { window?.makeFirstResponder(self) }
        guard let editor = currentEditor() as? NSTextView, NSMaxRange(range) <= (editor.string as NSString).length else { return }
        editor.insertText(text, replacementRange: range)
    }
    /// ⌘V com imagem ou arquivo vira anexo; com texto, segue o caminho normal.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if currentEditor() != nil, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, event.charactersIgnoringModifiers?.lowercased() == "v" {
            let found = PastedAttachment.read(.general)
            if !found.isEmpty { pasted?(found); return true }
        }
        return super.performKeyEquivalent(with: event)
    }
    /// Shift segurado na tecla que está sendo tratada agora.
    var shiftDown: () -> Bool = { NSApp.currentEvent.map { $0.type == .keyDown && $0.modifierFlags.contains(.shift) } ?? false }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // Shift+Enter quebra a linha, mesmo com a lista de menções aberta; só o Enter envia.
        if commandSelector == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText(), shiftDown() {
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        let command: ComposerKey? = switch commandSelector {
        case #selector(NSResponder.moveUp(_:)): .up
        case #selector(NSResponder.moveDown(_:)): .down
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertNewline(_:)): .pick
        case #selector(NSResponder.cancelOperation(_:)): .close
        default: nil
        }
        if let command, !textView.hasMarkedText(), key?(command) == true { return true }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) { sendDraft(); return true }
        return false
    }
    @objc func sendDraft() {
        (currentEditor() as? NSTextView)?.unmarkText()
        changed?(currentDraft); submit?()
    }
}
