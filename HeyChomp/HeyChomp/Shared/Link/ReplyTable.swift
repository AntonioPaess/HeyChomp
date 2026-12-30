import SwiftUI

/// Uma tabela que a IA escreveu com barras e traços. Compilada nos dois apps, para sair igual.
struct ReplyTable: Equatable, Sendable {
    var header: [String]
    var rows: [[String]]

    enum Piece: Equatable, Sendable { case text(String), table(ReplyTable) }

    /// Separa o texto das tabelas, na ordem. Dentro de um bloco de código nada muda.
    static func split(_ text: String) -> [Piece] {
        let lines = text.components(separatedBy: "\n")
        var pieces: [Piece] = [], words: [String] = [], index = 0, inCode = false
        func flush() {
            let joined = words.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.trimmingCharacters(in: .whitespaces).isEmpty { pieces.append(.text(joined)) }
            words = []
        }
        while index < lines.count {
            if lines[index].hasPrefix("```") { inCode.toggle() }
            if !inCode, let (table, next) = read(lines, at: index) { flush(); pieces.append(.table(table)); index = next; continue }
            words.append(lines[index]); index += 1
        }
        flush()
        return pieces
    }

    /// Uma tabela começa por um título e, embaixo, uma linha só de traços com o mesmo número de colunas.
    static func read(_ lines: [String], at start: Int) -> (table: ReplyTable, next: Int)? {
        guard start + 1 < lines.count, lines[start].contains("|") else { return nil }
        let header = cells(lines[start]), marks = cells(lines[start + 1])
        guard header.count >= 2, marks.count == header.count, marks.allSatisfy({ $0.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil }) else { return nil }
        var rows: [[String]] = [], index = start + 2
        while index < lines.count, lines[index].contains("|") {
            let found = cells(lines[index])
            rows.append((0..<header.count).map { $0 < found.count ? found[$0] : "" })
            index += 1
        }
        return (ReplyTable(header: header, rows: rows), index)
    }

    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|"), !text.hasSuffix("\\|") { text.removeLast() }
        return text.replacingOccurrences(of: "\\|", with: "\u{1}").components(separatedBy: "|").map { $0.replacingOccurrences(of: "\u{1}", with: "|").trimmingCharacters(in: .whitespaces) }
    }

    /// Colunas de números ficam alinhadas à direita, para comparar de cima a baixo.
    func isNumeric(_ column: Int) -> Bool {
        let filled = rows.map { Self.plain($0[column]) }.filter { !$0.isEmpty }
        return column > 0 && !filled.isEmpty && filled.allSatisfy { $0.range(of: #"^(R\$|US\$|€|[-+−~≈])?\s*\d[\d.,:h%]*(\s*\p{L}{1,5}\.?(/\p{L}+)?|\s*%)?$"#, options: .regularExpression) != nil }
    }

    /// Uma linha para colar em planilha: colunas separadas por tabulação, sem as marcas do texto.
    static func line(_ cells: [String]) -> String { cells.map { plain($0).replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t") }
    var copied: String { ([header] + rows).map(Self.line).joined(separator: "\n") }

    static func plain(_ cell: String) -> String { String(shown(cell).characters) }
    static func shown(_ cell: String) -> AttributedString { (try? AttributedString(markdown: cell, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(cell) }
}

struct ReplyTableView: View {
    let table: ReplyTable
    let size: CGFloat
    let ink: Color, muted: Color, line: Color, fill: Color

    var body: some View {
        // Cabe na conversa ou desliza de lado; nunca espreme as colunas.
        ViewThatFits(in: .horizontal) {
            if table.header.count <= 3 { grid(wraps: true).frame(maxWidth: .infinity) }
            grid(wraps: false)
            ScrollView(.horizontal, showsIndicators: false) { grid(wraps: false) }
        }
        .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        #if os(macOS)
        // A seleção com o mouse não atravessa células: o botão deixa claro que dá para copiar.
        .overlay(alignment: .topTrailing) {
            if hovered || copied {
                Button { Self.put(table.copied); copied = true; Task { try? await Task.sleep(for: .seconds(1.5)); copied = false } } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 11)).foregroundStyle(muted).frame(width: 24, height: 24)
                        .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(line, lineWidth: 1) }.contentShape(Rectangle())
                }.buttonStyle(.plain).padding(4).help(tr("Copiar tabela", "Copy table")).accessibilityLabel(tr("Copiar tabela", "Copy table"))
            }
        }
        .onHover { hovered = $0 }
        #endif
    }
    #if os(macOS)
    @State private var hovered = false
    @State private var copied = false
    #endif
    private static func put(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #endif
    }

    private func grid(wraps: Bool) -> some View {
        let numeric = table.header.indices.map(table.isNumeric)
        return Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            row(table.header, numeric, wraps: wraps, isHeader: true)
            ForEach(table.rows.indices, id: \.self) { index in
                line.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                row(table.rows[index], numeric, wraps: wraps, isHeader: false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(zip(table.header, table.rows[index]).map { "\(ReplyTable.plain($0)): \(ReplyTable.plain($1))" }.joined(separator: ", "))
            }
        }
    }

    private func row(_ cells: [String], _ numeric: [Bool], wraps: Bool, isHeader: Bool) -> some View {
        GridRow {
            ForEach(cells.indices, id: \.self) { column in
                Text(ReplyTable.shown(cells[column])).font(.system(size: isHeader ? size - 1.5 : size, weight: isHeader ? .medium : .regular)).monospacedDigit()
                    .foregroundStyle(isHeader ? muted : ink).multilineTextAlignment(numeric[column] ? .trailing : .leading)
                    .lineLimit(wraps ? nil : 1).fixedSize(horizontal: !wraps, vertical: true)
                    .frame(maxWidth: wraps ? .infinity : nil, alignment: numeric[column] ? .trailing : .leading)
                    .padding(.horizontal, 12).padding(.vertical, isHeader ? 8 : 9)
                    .gridColumnAlignment(numeric[column] ? .trailing : .leading)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button(tr("Copiar célula", "Copy cell")) { Self.put(ReplyTable.plain(cells[column])) }
                        Button(tr("Copiar linha", "Copy row")) { Self.put(ReplyTable.line(cells)) }
                        Button(tr("Copiar tabela", "Copy table")) { Self.put(table.copied) }
                    }
            }
        }
    }
}
