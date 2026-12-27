import SwiftUI

extension View {
    /// Cartão padrão, de vidro. `stroke` só quando o cartão pede a pessoa.
    func card(padding: CGFloat = 16, stroke: Color? = nil) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).fill(Palette.glass))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(stroke.map(AnyShapeStyle.init) ?? AnyShapeStyle(Palette.rim), lineWidth: 1))
    }

    /// Tela preta com rolagem e respiro lateral.
    func screen() -> some View {
        self.background(Palette.page.ignoresSafeArea())
    }
}

struct ScreenScroll<Content: View>: View {
    var spacing: CGFloat = Metrics.spacing
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing, content: content)
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.vertical, 12)
        }
        .screen()
    }
}

/// Lista do sistema com a cara do app: é ela que dá o gesto de deslizar.
struct CardList<Content: View>: View {
    var gap: CGFloat = 6
    @ViewBuilder var content: () -> Content

    var body: some View {
        List {
            Group(content: content)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: gap, leading: Metrics.screenPadding, bottom: gap, trailing: Metrics.screenPadding))
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.vertical, 6, for: .scrollContent)
        .screen()
    }
}

/// Número grande com rótulo em cima e detalhe embaixo.
struct StatCard: View {
    let label: String
    let value: String
    var detail: String?
    var progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(Palette.muted)
            Text(value).font(Typography.number).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 6)
            if let progress { ProgressTrack(progress: progress) }
            if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.muted).lineLimit(2) }
        }
        .frame(minHeight: 88)
        .card()
        .accessibilityElement(children: .combine)
    }
}

struct ProgressTrack: View {
    var progress: Double
    var tint = Palette.accent

    var body: some View {
        Capsule().fill(Palette.track).frame(height: 5)
            .overlay(alignment: .leading) {
                GeometryReader { area in Capsule().fill(tint).frame(width: area.size.width * min(1, max(0, progress))) }
            }
            .accessibilityHidden(true)
    }
}

struct Ring<Center: View>: View {
    var progress: Double
    var tint = Palette.accent
    var width: CGFloat = 9
    @ViewBuilder var center: () -> Center

    var body: some View {
        ZStack {
            Circle().inset(by: width / 2).stroke(Palette.track, lineWidth: width)
            Circle().inset(by: width / 2).trim(from: 0, to: min(1, max(0, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
            center()
        }
    }
}

struct CardTitle: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline.weight(.medium)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(Palette.muted) }
        }
    }
}

/// Linha com título à esquerda e valor à direita.
struct ValueRow: View {
    let title: String
    var detail: String?
    var value = ""
    var tint = Palette.ink
    var opens = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout)
                if let detail, !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.muted) }
            }
            Spacer(minLength: 8)
            Text(value).font(.callout).monospacedDigit().foregroundStyle(tint).multilineTextAlignment(.trailing)
            if opens { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted) }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Falta um dado: diz por quê e oferece o próximo passo.
struct EmptyCard: View {
    let title: String
    let text: String
    var action: String?
    var perform: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline.weight(.medium))
            Text(text).font(.subheadline).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action, action: perform).buttonStyle(.chompPrimary).padding(.top, 4) }
        }
        .card()
    }
}

/// Topo da tela de um agente.
struct AgentHeader: View {
    let agent: Agent

    var body: some View {
        HStack(spacing: 14) {
            AgentAvatar(agent: agent, size: 62)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name).font(Typography.agentName).accessibilityAddTraits(.isHeader)
                Text(agent.tagline).font(.subheadline).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 4)
    }
}

/// Barra "Pergunte ao..." que abre a conversa.
struct AskBar: View {
    let agent: Agent
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            Button { router.push(.chat(.agent(agent))) } label: {
                Text(agent.askPrompt).font(.body).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 16).padding(.vertical, 15).contentShape(Rectangle())
            }
            Button { router.voice = .agent(agent) } label: {
                Image(systemName: "mic").font(.body).foregroundStyle(Palette.ink).frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel(tr("Falar com \(agent.name)", "Talk to \(agent.name)"))
        }
        .buttonStyle(.hapticPlain)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.glass))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.rim))
    }
}

/// Rosto de um bot criado pela pessoa.
struct BotFace: View {
    var color: UInt32
    var trait: Bot.Trait
    var size: CGFloat = 40

    init(_ bot: Bot, size: CGFloat = 40) { self.init(color: bot.color, trait: bot.trait, size: size) }
    init(color: UInt32, trait: Bot.Trait, size: CGFloat = 40) { self.color = color; self.trait = trait; self.size = size }

    private var tint: Color { Color(hex: color) }

    var body: some View {
        ZStack(alignment: .bottom) {
            UnevenRoundedRectangle(topLeadingRadius: size * 0.4, bottomLeadingRadius: size * 0.26, bottomTrailingRadius: size * 0.26, topTrailingRadius: size * 0.4, style: .continuous)
                .fill(Color(hex: 0x2A2A2E))
                .strokeBorder(tint, lineWidth: max(1.5, size / 40))
                .frame(width: size * 0.84, height: size * 0.72)
            HStack(spacing: size * 0.12) { eye; eye }.padding(.bottom, size * 0.3)
            Canvas { context, area in draw(in: &context, side: area.width) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var eye: some View { Ellipse().fill(Color(hex: 0xF2EBDD)).frame(width: size * 0.1, height: size * 0.15) }

    private func draw(in context: inout GraphicsContext, side: CGFloat) {
        let u = side / 100
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * u, y: y * u, width: w * u, height: h * u) }
        let ink = GraphicsContext.Shading.color(tint)
        switch trait {
        case .glasses:
            var path = Path()
            path.addEllipse(in: rect(26, 53, 20, 20)); path.addEllipse(in: rect(54, 53, 20, 20))
            path.move(to: point(46, 63)); path.addLine(to: point(54, 63))
            context.stroke(path, with: ink, lineWidth: 3.5 * u)
        case .headphones:
            var band = Path(); band.addArc(center: point(50, 58), radius: 36 * u, startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
            context.stroke(band, with: ink, lineWidth: 6 * u)
            context.fill(Path(roundedRect: rect(6, 50, 14, 24), cornerRadius: 6 * u), with: ink)
            context.fill(Path(roundedRect: rect(80, 50, 14, 24), cornerRadius: 6 * u), with: ink)
        case .cap:
            var path = Path(); path.move(to: point(22, 38)); path.addQuadCurve(to: point(50, 14), control: point(22, 14)); path.addQuadCurve(to: point(78, 38), control: point(78, 14)); path.closeSubpath()
            context.fill(path, with: ink)
            context.fill(Path(roundedRect: rect(48, 34, 44, 6), cornerRadius: 3 * u), with: ink)
        case .sprout:
            var stem = Path(); stem.move(to: point(50, 32)); stem.addLine(to: point(50, 18)); context.stroke(stem, with: ink, lineWidth: 3 * u)
            var leaves = Path()
            leaves.move(to: point(50, 20)); leaves.addQuadCurve(to: point(32, 5), control: point(33, 20)); leaves.addQuadCurve(to: point(50, 20), control: point(50, 5))
            leaves.move(to: point(50, 23)); leaves.addQuadCurve(to: point(67, 9), control: point(66, 23)); leaves.addQuadCurve(to: point(50, 23), control: point(50, 9))
            context.fill(leaves, with: ink)
        case .tie:
            var path = Path(); path.move(to: point(45, 76)); path.addLines([point(55, 76), point(53, 82), point(57, 96), point(50, 100), point(43, 96), point(47, 82)]); path.closeSubpath()
            context.fill(path, with: ink)
        case .pencil:
            var path = Path(); path.move(to: point(66, 94)); path.addLines([point(70, 83), point(90, 63), point(97, 70), point(77, 90)]); path.closeSubpath()
            context.fill(path, with: ink)
        }
    }
}

/// Rosto de quem fala: agente ou bot.
struct SpeakerFace: View {
    let kind: Conversation.Kind
    var size: CGFloat = 44
    @Environment(AppModel.self) private var app

    var body: some View {
        switch kind {
        case .agent(let agent), .chat(let agent, _): AgentAvatar(agent: agent, size: size)
        case .bot(let id):
            if let bot = app.bot(id) { BotFace(bot, size: size) } else { Image(systemName: "questionmark").frame(width: size, height: size) }
        case .team: pair(AnyView(AgentAvatar(agent: .chomp, size: size * 0.66, showsRing: false)), AnyView(AgentAvatar(agent: .rita, size: size * 0.66, showsRing: false)))
        case .project(let id):
            let bots = app.archive.projects.first { $0.id == id }?.bots ?? []
            if bots.isEmpty { Image(systemName: "folder").font(.title3).foregroundStyle(Palette.muted).frame(width: size, height: size) }
            else { pair(AnyView(BotFace(bots[0], size: size * 0.7)), bots.count > 1 ? AnyView(BotFace(bots[1], size: size * 0.7)) : nil) }
        }
    }

    private func pair(_ first: AnyView, _ second: AnyView?) -> some View {
        ZStack {
            first.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: second == nil ? .center : .topLeading)
            if let second { second.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing) }
        }
        .frame(width: size, height: size)
    }
}

/// Iniciais da pessoa.
struct PersonBadge: View {
    let name: String
    var size: CGFloat = 38

    var body: some View {
        Circle().fill(Color(hex: 0xE8F5EE)).frame(width: size, height: size)
            .overlay {
                Group {
                    if let initials = PersonInitials.text(name) { Text(initials).font(.system(size: size * 0.34, weight: .semibold)) }
                    else { Image(systemName: "person.fill").font(.system(size: size * 0.4)) }
                }
                .foregroundStyle(Color(hex: 0x0B1A12))
            }
            .accessibilityHidden(true)
    }
}
