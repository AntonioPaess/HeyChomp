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
    func makeNSView(context: Context) -> AgentChatEditor {
        let field = AgentChatEditor()
        connect(field)
        return field
    }
    func updateNSView(_ field: AgentChatEditor, context: Context) {
        connect(field)
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        field.update(text: text, focusID: focusID)
    }
    /// Cresce com o texto (ditado longo) até um limite; depois rola dentro da caixa.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AgentChatEditor, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(for: width, text: text))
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
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    static let heights: ClosedRange<CGFloat> = 18...160
    func height(for width: CGFloat, text: String) -> CGFloat {
        let probe = NSTextFieldCell(textCell: text.isEmpty ? " " : text)
        probe.font = font; probe.wraps = true; probe.isScrollable = false
        let needed = probe.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height
        return min(max(ceil(needed), Self.heights.lowerBound), Self.heights.upperBound)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func update(text: String, focusID: String?) {
        // The field editor owns uncommitted text while the panel is focused.
        // Comparing against stringValue can overwrite an edit or IME input on
        // an unrelated SwiftUI refresh before AppKit commits the cell value.
        if lastBoundText != text || lastFocusID != focusID {
            if currentDraft != text { stringValue = text }
            lastBoundText = text
        }
        if lastFocusID != focusID { lastFocusID = focusID; requestFocus() }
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
    func controlTextDidChange(_ notification: Notification) { changed?(currentDraft); reportCaret() }
    private func reportCaret() { if let editor = currentEditor() { caret?(editor.selectedRange.location) } }
    func textViewDidChangeSelection(_ notification: Notification) { reportCaret() }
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
