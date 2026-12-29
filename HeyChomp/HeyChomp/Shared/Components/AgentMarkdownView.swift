// Adapted from Coucou, MIT Copyright (c) 2026 Louis Raillé.
// Commit 71b773f08101237e1ec950efdaee17a626c830e6; see THIRD_PARTY_NOTICES.md.
import AppKit
import SwiftUI

// MARK: - Markdown renderer for chat assistant messages

struct AgentMarkdownView: View {
    let markdown: String
    /// Só quem faz compras (o Toni, ou o Chomp entregando o que ele achou) mostra cartões de produto.
    var shops = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale
    @Environment(\.islandPreview) private var preview
    private var en: Bool { locale.language.languageCode?.identifier == "en" }
    private var textColor: Color { AdaRoomTheme.assistantTextColor(for: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // As imagens de teste não desenham AppKit: nelas fica o texto comum.
            if preview { ForEach(Array(AgentMarkdown.parse(markdown).enumerated()), id: \.offset) { _, block in blockView(block) } }
            else {
                ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                    switch piece {
                    case .text(let text): SelectableText(text: text, key: "\(scheme)|\(text.string)|\(markdown.hashValue)", whole: markdown, en: en)
                    case .other(let block): blockView(block)
                    }
                }
            }
            let products = shops ? ReplyProduct.find(markdown) : []
            if !products.isEmpty {
                ReplyProductsView(products: products, en: locale.language.languageCode?.identifier == "en", size: 13, ink: textColor.opacity(0.92), muted: CompanionStyle.muted, line: CompanionStyle.separator, fill: CompanionStyle.surface).padding(.top, 6)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return .discarded }
            let safe = url
            NSWorkspace.shared.open(safe)
            return .handled
        })
    }

    private enum Piece { case text(NSAttributedString), other(AgentMarkdownBlock) }
    /// Tudo o que é texto e está junto vira um pedaço só, para a seleção passar de uma linha a outra.
    private var pieces: [Piece] {
        var found: [Piece] = [], open: [NSAttributedString] = []
        func close() { if !open.isEmpty { found.append(.text(MessageInk.join(open))); open = [] } }
        for block in AgentMarkdown.parse(markdown) {
            if let text = MessageInk.block(block, ink: textColor) { open.append(text) } else { close(); found.append(.other(block)) }
        }
        close()
        return found
    }

    @ViewBuilder
    private func blockView(_ block: AgentMarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(inlineAttributed(text))
                .font(.system(size: level <= 2 ? 14 : 13, weight: level <= 2 ? .bold : .semibold))
                .foregroundStyle(textColor)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

        case .paragraph(let text):
            Text(inlineAttributed(text))
                .font(.system(size: 12.5))
                .foregroundStyle(textColor.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

        case .codeBlock(_, let code):
            HStack(alignment: .top) {
                Group {
                    if preview { Text(code).font(.system(size: 11, design: .monospaced)).foregroundStyle(textColor.opacity(0.93)).fixedSize(horizontal: false, vertical: true) }
                    else { SelectableText(text: NSAttributedString(string: code, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor(textColor.opacity(0.93))]), key: "\(scheme)|\(code)", whole: markdown, en: en) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                AgentCodeCopyButton(text: code)
            }
            .padding(10)
            .background(scheme == .dark ? AgentChatColor.hex(0x0D0E12) : Color.black.opacity(0.035))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(scheme == .dark ? CompanionStyle.edge.opacity(0.08) : Color.black.opacity(0.08), lineWidth: 1))

        case .listItem(let prefix, let text, let indent):
            HStack(alignment: .top, spacing: 6) {
                Text(prefix)
                    .font(.system(size: 12.5))
                    .foregroundColor(AgentChatColor.hex(0x6B7079))
                    .frame(minWidth: prefix.count > 2 ? 20 : 10, alignment: .leading)
                Text(inlineAttributed(text))
                    .font(.system(size: 12.5))
                    .foregroundStyle(textColor.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.leading, CGFloat(indent) * 12)

        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                Rectangle()
                    .fill(AgentChatColor.hex(0x4B5563))
                    .frame(width: 2)
                    .clipShape(Capsule())
                Text(inlineAttributed(text))
                    .font(.system(size: 12.5))
                    .foregroundStyle(textColor.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

        case .table(let table):
            ReplyTableView(table: table, size: 12.5, ink: textColor.opacity(0.92), muted: CompanionStyle.muted, line: CompanionStyle.separator, fill: CompanionStyle.surface).padding(.vertical, 4)

        case .rule:
            Divider().opacity(0.3)
        }
    }

    private func inlineAttributed(_ text: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        options.failurePolicy = .returnPartiallyParsedIfPossible
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Copy button

private struct AgentCodeCopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            withAnimation { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation { copied = false }
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10))
                .foregroundColor(copied ? AgentChatColor.hex(0x22C55E) : AgentChatColor.hex(0x6B7079))
        }
        .buttonStyle(.plain)
        .frame(width: 22, height: 22)
        .background(CompanionStyle.edge.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
