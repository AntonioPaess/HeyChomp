import SwiftUI

/// Botão verde da apresentação.
struct OnboardingActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return configuration.label.font(.system(size: 15, weight: .medium)).lineLimit(1).foregroundStyle(CompanionStyle.accentOnFill)
            .padding(.horizontal, 28).frame(minWidth: 132).frame(height: 46)
            .background(CompanionStyle.accent, in: shape).contentShape(shape)
            .opacity(enabled ? configuration.isPressed ? 0.82 : 1 : 0.4)
    }
}

/// O Chomp falando, com o canto de baixo mais reto do lado dele.
struct OnboardingSpeech: View {
    let text: String
    var body: some View {
        Text(verbatim: text).font(.system(size: 15)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18).padding(.vertical, 13)
            .background(Color.white.opacity(0.08), in: shape).overlay { shape.strokeBorder(Color.white.opacity(0.13), lineWidth: 1) }
    }
    private var shape: UnevenRoundedRectangle { UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 6, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous) }
}

/// Coloca os itens lado a lado e quebra a linha quando não cabem.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? places.map { $0.maxX }.max() ?? 0, height: places.map { $0.maxY }.max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }
    private func arrange(_ views: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return views.map { view in
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            defer { x += size.width + spacing; line = max(line, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// O que a pessoa gosta e do que quer ser poupada. Usado na apresentação e em Ajustes › Conta.
struct AboutPersonPicker: View {
    @Binding var about: AboutPerson
    let en: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(en ? "I like" : "Eu curto").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            ChipFlow { ForEach(AboutPerson.Like.allCases, id: \.self) { item in
                chip(item.title(en), on: about.likes.contains(item), ink: .black, fill: CompanionStyle.ink, edge: CompanionStyle.ink) { about.likes.formSymmetricDifference([item]) }
            } }
            Text(en ? "Spare me from" : "Me poupa de").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).padding(.top, 8)
            ChipFlow { ForEach(AboutPerson.Chore.allCases, id: \.self) { item in
                chip(item.title(en), on: about.chores.contains(item), ink: Self.rose, fill: Self.rose.opacity(0.16), edge: Self.rose.opacity(0.45)) { about.chores.formSymmetricDifference([item]) }
            } }
        }
    }
    private static let rose = Color(red: 243 / 255, green: 198 / 255, blue: 203 / 255)
    private func chip(_ title: String, on: Bool, ink: Color, fill: Color, edge: Color, toggle: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button(action: toggle) {
            Text(verbatim: title).font(.system(size: 14)).foregroundStyle(on ? ink : CompanionStyle.ink)
                .padding(.horizontal, 15).frame(height: 36)
                .background(on ? fill : Color.white.opacity(0.05), in: shape)
                .overlay { shape.strokeBorder(on ? edge : Color.white.opacity(0.14), lineWidth: 1) }.contentShape(shape)
        }.buttonStyle(PressScale()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Uma tecla desenhada; afunda e acende enquanto a pessoa fala.
struct KeyCap: View {
    let label: String
    var pressed = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Text(verbatim: label).font(.system(size: 22)).padding(.horizontal, 20).frame(minWidth: 66).frame(height: 60)
            .background(LinearGradient(colors: [Color(white: 0.17), Color(white: 0.1)], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay { shape.strokeBorder(pressed ? CompanionStyle.accent : Color.white.opacity(0.18), lineWidth: 1) }
            .background { shape.fill(Color(white: 0.05)).offset(y: pressed ? 2 : 5) }
            .background { if pressed { shape.stroke(CompanionStyle.accent.opacity(0.2), lineWidth: 8) } }
            .offset(y: pressed ? 3 : 0)
    }
}

/// Cartão de escolha com a bolinha à esquerda.
struct OnboardingChoice: View {
    let title: String, detail: String
    var tag: String?
    let on: Bool
    let pick: () -> Void
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: pick) {
            HStack(spacing: 14) {
                Circle().strokeBorder(on ? CompanionStyle.accent : Color.white.opacity(0.35), lineWidth: on ? 6 : 1.5).frame(width: 19, height: 19)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.system(size: 15))
                    Text(verbatim: detail).font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if let tag { Text(verbatim: tag).font(.system(size: 12)).foregroundStyle(CompanionStyle.accent) }
            }
            .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 68)
            .background(on ? AnyShapeStyle(CompanionStyle.accent.opacity(0.07)) : AnyShapeStyle(Color.white.opacity(0.05)), in: shape)
            .overlay { shape.strokeBorder(on ? CompanionStyle.accent : Color.white.opacity(0.1), lineWidth: 1) }.contentShape(shape)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
