import SwiftUI

/// A grade única das páginas: linhas de cartões da mesma altura, 14 pt entre eles, sempre nas
/// mesmas colunas. A página conhece a altura visível e usa o que sobra, sem esticar cartão vazio.
extension EnvironmentValues {
    private struct PageHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 660 }
    /// Altura visível da página, dentro da janela.
    var pageHeight: CGFloat { get { self[PageHeightKey.self] } set { self[PageHeightKey.self] = newValue } }
}

/// Quanto espaço a página tem. Na janela, o de sempre; no widget, a largura do lugar onde ele está:
/// a gaveta lateral é uma coluna, o notch é mais largo. Os cartões são os mesmos.
struct PageFit: Equatable {
    var width: CGFloat?
    static let window = PageFit()
    var widget: Bool { width != nil }
    /// Um cartão embaixo do outro.
    var column: Bool { width.map { $0 < 470 } ?? false }
    /// A gaveta lateral: nem duas colunas pequenas de texto cabem.
    var slim: Bool { width.map { $0 < 400 } ?? false }
}
extension EnvironmentValues {
    private struct PageFitKey: EnvironmentKey { static let defaultValue = PageFit.window }
    var pageFit: PageFit { get { self[PageFitKey.self] } set { self[PageFitKey.self] = newValue } }
}

enum PageGrid {
    static let gap: CGFloat = 14
    /// O que sobra para os cartões, tirando a margem e o título da página.
    static func body(_ page: CGFloat, below: CGFloat = 0) -> CGFloat { min(780, max(0, page - WorkspaceMetrics.pageInset * 2 - 96 - below)) }
}

/// Uma linha: todos os cartões com a altura do mais alto, ou `height` quando ele é maior.
struct PageRow<Content: View>: View {
    var height: CGFloat = 0
    @ViewBuilder var content: Content
    @Environment(\.pageFit) private var fit
    var body: some View {
        if fit.column { VStack(spacing: 10) { content }.fixedSize(horizontal: false, vertical: true) }
        else { row }
    }
    private var row: some View {
        HStack(alignment: .top, spacing: fit.widget ? 10 : PageGrid.gap) { content }.frame(minHeight: height).fixedSize(horizontal: false, vertical: true)
    }
}

/// Duas colunas fixas, a principal com 60%: as bordas de uma linha caem nas da outra.
struct PageColumns<Main: View, Side: View>: View {
    var height: CGFloat = 0
    /// Ocupa o que sobra da página em vez da própria altura.
    var fills = false
    @ViewBuilder var main: Main
    @ViewBuilder var side: Side
    @State private var width: CGFloat = 0
    var body: some View {
        HStack(alignment: .top, spacing: PageGrid.gap) { main; side.frame(width: max(220, (width - PageGrid.gap) * 0.4)) }
            .frame(minHeight: height).fixedSize(horizontal: false, vertical: !fills)
            .background { GeometryReader { area in Color.clear.onChange(of: area.size.width, initial: true) { width = area.size.width } } }
    }
}

struct PageTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    @Environment(\.pageFit) private var fit
    var body: some View { Text(verbatim: text).font(.system(size: fit.widget ? 16 : 20, weight: .light)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader) }
}

/// Cartão de página: título leve, algo pequeno à direita e o conteúdo.
struct PageCard<Trailing: View, Content: View>: View {
    var title: String?
    var spacing: CGFloat = 14
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Environment(\.pageFit) private var fit
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if let title { HStack(alignment: .firstTextBaseline, spacing: 10) { PageTitle(title); Spacer(minLength: 0); trailing.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }.frame(minHeight: 26) }
            content
        }
        .font(.system(size: 13)).padding(fit.widget ? 16 : 20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).dashCard(radius: fit.widget ? 18 : 24)
    }
}
extension PageCard where Trailing == EmptyView {
    init(title: String? = nil, spacing: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.title = title; self.spacing = spacing; trailing = EmptyView(); self.content = content()
    }
}

/// Escolha única em blocos iguais, com o atual destacado.
struct PageChoices<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    var columns: Int
    var height: CGFloat = 36
    let title: (Value) -> String
    @Environment(\.pageFit) private var fit
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: fit.slim && columns > 3 ? 3 : columns), spacing: 8) {
            ForEach(values, id: \.self) { value in
                let on = selection == value, shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                Button { selection = value } label: {
                    Text(verbatim: title(value)).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.muted)
                        .frame(maxWidth: .infinity).frame(height: height).background(CompanionStyle.edge.opacity(on ? 0.14 : 0.05), in: shape)
                        .overlay { shape.strokeBorder(CompanionStyle.edge.opacity(on ? 0.28 : 0.06), lineWidth: 1) }.contentShape(shape)
                }.buttonStyle(PressScale()).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

/// Uma linha de ajuste dentro de um cartão: nome, explicação e o controle.
struct PageSetting<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                if let detail { Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            control.fixedSize()
        }.frame(minHeight: 28)
    }
}
/// Um `Toggle` comum desenhado como os outros ajustes: nome à esquerda, chave à direita.
struct PageToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) { configuration.label; Spacer(minLength: 0); Toggle(isOn: configuration.$isOn) { configuration.label }.labelsHidden().toggleStyle(WorkspaceSwitchStyle()) }.frame(minHeight: 28)
    }
}
struct PageToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    var body: some View { PageSetting(title: title, detail: detail) { Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(WorkspaceSwitchStyle()) } }
}

extension View {
    /// Linha de lista: todas dividem a altura do cartão por igual, com um fio entre elas.
    func pageLine(first: Bool = false) -> some View {
        padding(.vertical, 6).frame(maxHeight: .infinity).frame(minHeight: 42).overlay(alignment: .top) { if !first { Rectangle().fill(CompanionStyle.edge.opacity(0.07)).frame(height: 1) } }
    }
}

/// Barras miúdas sem rótulo: o último dia aceso, os outros em cinza.
struct MiniBars: View {
    let values: [Int]
    /// Barras largas, do tamanho do cartão.
    var wide = false
    var body: some View {
        let top = CGFloat(max(1, values.max() ?? 1))
        GeometryReader { area in
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(values.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3).fill(CompanionStyle.edge.opacity(values[index] == 0 ? 0.12 : index == values.count - 1 ? 0.95 : 0.3))
                        .frame(maxWidth: wide ? 60 : 14).frame(height: values[index] == 0 ? 3 : max(5, area.size.height * CGFloat(values[index]) / top))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }.accessibilityHidden(true)
    }
}

/// Um ponto por entrega, empilhados por dia. A malha apagada mostra o tamanho da escala.
struct DeliveryDots: View {
    let values: [Int]
    var body: some View {
        GeometryReader { area in
            let rows = max(3, min(6, Int(area.size.height / 13)))
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(values.indices, id: \.self) { index in
                    VStack(spacing: 6) {
                        ForEach(0..<rows, id: \.self) { row in
                            Circle().fill(CompanionStyle.edge.opacity(rows - row > values[index] ? 0.10 : index == values.count - 1 ? 0.95 : 0.38)).frame(width: 7, height: 7)
                        }
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }.accessibilityHidden(true)
    }
}

/// Número do dia: nome, número fino e a comparação à esquerda; a forma do dado à direita.
struct DayFigure<Shape: View>: View {
    let title: String
    let value: String
    let detail: String
    var quiet = false
    /// A forma ocupa o que sobra do cartão, para uma lista ao lado do número.
    var wide = false
    let action: () -> Void
    @ViewBuilder var shape: Shape
    @State private var hovering = false
    @State private var width: CGFloat = 0
    /// Cartão estreito fica só com o número: a forma espremida não se lê e sai pela borda.
    private var showsShape: Bool { width >= (wide ? 430 : 210) }
    var body: some View {
        Button(action: action) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                    Text(verbatim: value).font(.system(size: quiet ? 20 : 38, weight: quiet ? .light : .thin)).monospacedDigit().foregroundStyle(quiet ? CompanionStyle.muted : CompanionStyle.ink).lineLimit(1).minimumScaleFactor(0.6)
                    if !wide { Spacer(minLength: 0) }
                    Text(verbatim: detail).font(.system(size: wide ? 14 : 12)).foregroundStyle(wide ? CompanionStyle.ink : CompanionStyle.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }.frame(width: wide ? 230 : nil, alignment: .leading).frame(maxHeight: .infinity, alignment: .topLeading).layoutPriority(1)
                if !wide { Spacer(minLength: 0) }
                if showsShape { shape.frame(maxWidth: wide ? .infinity : 150, maxHeight: .infinity).padding(.top, 4) }
            }
            .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background { GeometryReader { area in Color.clear.onChange(of: area.size.width, initial: true) { width = area.size.width } } }.dashCard()
            .overlay { if hovering { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.2), lineWidth: 1) } }.contentShape(Rectangle())
        }.buttonStyle(PressScale()).focusEffectDisabled().onHover { hovering = $0 }.accessibilityLabel("\(title), \(value), \(detail)")
    }
}

/// Dois cartões curtos: lado a lado na janela baixa, um embaixo do outro na alta, para a página não acabar no meio.
struct PagePair<First: View, Second: View>: View {
    @ViewBuilder var first: First
    @ViewBuilder var second: Second
    @Environment(\.pageHeight) private var pageHeight
    var body: some View {
        if pageHeight > 740 { VStack(spacing: PageGrid.gap) { first; second } } else { PageRow { first; second } }
    }
}
