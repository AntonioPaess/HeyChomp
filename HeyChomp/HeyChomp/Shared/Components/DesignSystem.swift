import AppKit
import SwiftUI

// HeyChomp visual system v6 "Gelo" (01/12/2026); see
// Design/Concepts/redesign-minimalista-2026-12-01/. Graphite with ice blue, one
// accent per appearance, glass cards. The characters are the only colour in the
// window: an agent's own colour is a ring around their face, nothing else.
enum CompanionStyle {
    static let notchBlack = Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)
    // Preto com vidro no escuro; no claro, papel cinza com cartões brancos. A menta é a única cor nos dois.
    /// O véu dos cartões: claro por cima do preto, branco por cima do cinza.
    static let veilTop = adaptive(dark: (255, 255, 255), light: (255, 255, 255), alpha: (0.095, 1))
    static let veilBottom = adaptive(dark: (255, 255, 255), light: (255, 255, 255), alpha: (0.045, 0.88))
    static let rimTop = adaptive(dark: (255, 255, 255), light: (0, 0, 0), alpha: (0.20, 0.07))
    static let rimBottom = adaptive(dark: (255, 255, 255), light: (0, 0, 0), alpha: (0.04, 0.12))
    static let background = adaptive(dark: (0, 0, 0), light: (243, 243, 245))
    static let surface = adaptive(dark: (22, 22, 24), light: (255, 255, 255))
    static let separator = adaptive(dark: (44, 44, 48), light: (218, 218, 223))
    /// Chomp's mint, the only accent. Fills, switches, progress, charts and focus.
    static let accent = adaptive(dark: (62, 220, 154), light: (10, 127, 84), contrastDark: (111, 240, 184), contrastLight: (4, 92, 60))
    /// Label on an accent fill (10.5:1).
    static let accentOnFill = adaptive(dark: (4, 23, 15), light: (255, 255, 255))
    static let accentInk = adaptive(dark: (235, 235, 240), light: (40, 40, 45))
    /// Small metadata: 7.4:1 on black.
    static let muted = adaptive(dark: (142, 142, 150), light: (101, 101, 110), contrastDark: (190, 190, 198), contrastLight: (70, 70, 78))
    /// Losses and overruns: a quiet rose, text only, never a fill.
    static let negative = adaptive(dark: (236, 160, 168), light: (178, 48, 66))
    static let sidebar = adaptive(dark: (10, 10, 12), light: (250, 250, 251))
    static let ink = adaptive(dark: (245, 245, 247), light: (24, 24, 27))
    static let edge = adaptive(dark: (255, 255, 255), light: (0, 0, 0))
    /// Off-state outline and knob of switches (3:1 non-text on every floor).
    static let controlStroke = adaptive(dark: (120, 120, 128), light: (130, 130, 138), contrastDark: (170, 170, 178), contrastLight: (90, 90, 98))
    /// Light/dark pair, with optional Increase Contrast variants (spec §2.3 and §7).
    private static func adaptive(dark: (Double, Double, Double), light: (Double, Double, Double),
                                 contrastDark: (Double, Double, Double)? = nil, contrastLight: (Double, Double, Double)? = nil,
                                 alpha: (dark: Double, light: Double) = (1, 1)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]).map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
            let increased = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let rgb = isDark ? (increased ? contrastDark ?? dark : dark) : (increased ? contrastLight ?? light : light)
            return NSColor(srgbRed: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: isDark ? alpha.dark : alpha.light)
        })
    }
    /// What a screen owned by an agent is tinted with. In Gelo every wash is ice, so the
    /// window stays monochrome and only the characters carry colour.
    static func wash(_ persona: LocalChatPersona) -> Color { accent }
    /// The agent's own colour: rings around their face and nothing else. Never text or fills.
    static func agent(_ persona: LocalChatPersona) -> Color {
        switch persona {
        case .sig: adaptive(dark: (62, 220, 154), light: (0, 148, 95))
        case .rita: adaptive(dark: (219, 156, 246), light: (97, 33, 109))
        case .ada: adaptive(dark: (20, 151, 165), light: (11, 106, 135))
        case .gantt: adaptive(dark: (243, 227, 52), light: (119, 81, 19))
        case .elinor: adaptive(dark: (207, 123, 3), light: (204, 95, 1))
        case .toni: adaptive(dark: (169, 110, 252), light: (40, 6, 191))
        }
    }
}

enum WorkspaceMetrics {
    static let pageInset: CGFloat = 20
    static let sectionGap: CGFloat = 16
    static let contentWidth: CGFloat = 1180
    /// Coluna da conversa: usa a janela grande sem deixar a linha comprida demais para ler.
    static let chatWidth: CGFloat = 1040
    /// One focused column for tool pages (settings-pane width).
    static let toolWidth: CGFloat = 760
    /// Readable column for Hoje, Equipe and Biblioteca.
    static let readableWidth: CGFloat = 720
    static let cardInset: CGFloat = 12
    static let cardRadius: CGFloat = 14
}

enum WorkspaceTypography {
    static let title = Font.system(size: 17, weight: .semibold)
    static let hero = Font.system(size: 17, weight: .semibold)
    /// Numbers are the picture: large, thin, tabular.
    static let metric = Font.system(size: 34, weight: .thin).monospacedDigit()
    static let metricSmall = Font.system(size: 24, weight: .light).monospacedDigit()
    static let section = Font.system(size: 13, weight: .medium)
    static let body = Font.system(size: 13)
    static let caption = Font.system(size: 11)
    static let footnote = Font.system(size: 10)
}

// One restrained cadence for navigation, control feedback and first appearance.
// Repeated interactions never wait for decorative character choreography.
enum InterfaceMotion {
    static let feedbackDuration = 0.14
    static let pageDuration = 0.22
    static let arrivalDuration = 0.30
    static let feedback = Animation.easeOut(duration: feedbackDuration)
    static let page = Animation.easeOut(duration: pageDuration)
    static let arrival = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: arrivalDuration)
    /// O que abre, fecha ou desliza dentro da janela: paleta de comandos, barra lateral, seleção.
    static let panel = Animation.spring(duration: 0.3, bounce: 0.15)
    /// Intervalo entre um cartão e o próximo quando a página entra.
    static let stagger = 0.025
}

struct WorkspacePageArrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    @Environment(\.islandReduceMotion) private var reducedMotion
    @Environment(\.islandPreview) private var preview
    @State private var arrived = false
    private var visible: Bool { arrived || preview || reducedMotion || systemReducedMotion }
    func body(content: Content) -> some View {
        content.opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 6)
            .task {
                guard !arrived else { return }
                if reducedMotion || systemReducedMotion || preview { arrived = true }
                else { withAnimation(InterfaceMotion.arrival) { arrived = true } }
            }
    }
}

struct WorkspacePageHeading: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 44, weight: .thin))
                .foregroundStyle(CompanionStyle.ink)
            Text(subtitle).font(WorkspaceTypography.body).foregroundStyle(CompanionStyle.muted)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
    }
}

struct WorkspaceEmptyState: View {
    let title: String
    let detail: String
    let symbol: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 21, weight: .light))
                .foregroundStyle(.secondary).frame(width: 48, height: 48)
                .background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(title).font(WorkspaceTypography.section)
            Text(detail).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted)
                .multilineTextAlignment(.center).frame(maxWidth: 340)
        }.padding(.vertical, 28).frame(maxWidth: .infinity)
    }
}

private struct WorkspaceGlassKey: EnvironmentKey { static let defaultValue = false }
private struct SurfaceGlassEnabledKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var workspaceGlass: Bool { get { self[WorkspaceGlassKey.self] } set { self[WorkspaceGlassKey.self] = newValue } }
    var surfaceGlassEnabled: Bool { get { self[SurfaceGlassEnabledKey.self] } set { self[SurfaceGlassEnabledKey.self] = newValue } }
}

/// The window's ambient light: the base colour with soft, blurred glows of the team's
/// colours, so the glass cards above it have something to refract. Opaque when the
/// person asks macOS to reduce transparency.
struct WorkspaceBackdrop: View {
    // Sem foto, textura nem brilho colorido: o que chama o olho são os cartões e os personagens.
    var body: some View {
        CompanionStyle.background.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct WorkspaceSurface: ViewModifier {
    var selected = false
    var radius: CGFloat = WorkspaceMetrics.cardRadius
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Object cards stay opaque. Native navigation and toolbars own material.
        content.background(CompanionStyle.surface, in: shape)
            .overlay {
                shape.strokeBorder(selected ? CompanionStyle.accentInk.opacity(0.65) : CompanionStyle.edge.opacity(contrast == .increased ? 0.48 : 0.075), lineWidth: selected ? 1.5 : 0.7)
                    .allowsHitTesting(false)
            }
    }
}

struct CompanionButtonStyle: ButtonStyle {
    var primary = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        CompanionButtonBody(label: configuration.label, pressed: configuration.isPressed, primary: primary, compact: compact)
    }
}
private struct CompanionButtonBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let primary: Bool
    let compact: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandReduceMotion) private var preferenceReduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false
    var body: some View {
        let still = reduceMotion || preferenceReduceMotion
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        label.font(.system(size: compact ? 12 : 13, weight: .medium))
            .padding(.horizontal, compact ? 10 : 14).padding(.vertical, compact ? 4 : 6)
            .frame(minHeight: compact ? 24 : 28)
            .foregroundStyle(primary ? CompanionStyle.accentOnFill : CompanionStyle.ink)
            .background(primary ? CompanionStyle.accent : CompanionStyle.edge.opacity(hovered ? 0.10 : 0), in: shape)
            // Contorno fino, como os botões das páginas novas.
            .overlay { if !primary || contrast == .increased { shape.strokeBorder(CompanionStyle.edge.opacity(contrast == .increased ? 0.6 : 0.18), lineWidth: 1).allowsHitTesting(false) } }
            .opacity(enabled ? (pressed ? 0.85 : 1) : 0.42)
            .scaleEffect(pressed && !still ? 0.97 : 1)
            .animation(still ? .easeInOut(duration: 0.15) : .easeOut(duration: 0.12), value: hovered)
            .animation(still ? nil : .spring(duration: 0.18, bounce: 0), value: pressed)
            .onHover { hovered = $0 }
    }
}

struct WorkspaceSwitchStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.06))
                .overlay { Capsule().stroke(configuration.isOn ? Color.clear : CompanionStyle.controlStroke, lineWidth: 1.5).padding(0.75) }
                .frame(width: 36, height: 22)
            .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                Circle().fill(configuration.isOn ? CompanionStyle.accentOnFill : CompanionStyle.controlStroke)
                    .frame(width: 14, height: 14).padding(4)
            }
        }.buttonStyle(.plain).focusEffectDisabled()
            .animation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0), value: configuration.isOn)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
            }
    }
}

// Custom interaction avoids AppKit's rectangular mouse focus ring. Keyboard
// navigation and VoiceOver keep a real action and a rounded focus indicator.
struct CompanionInteraction<Content: View>: View {
    var action: () -> Void
    var content: Content
    @FocusState private var keyboardFocused: Bool
    @State private var pointerActivated = false
    init(action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.action = action; self.content = content()
    }
    var body: some View {
        content
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .onTapGesture { pointerActivated = true; action() }
            .focusable()
            .focused($keyboardFocused)
            .focusEffectDisabled()
            .background(keyboardFocused && !pointerActivated ? CompanionStyle.edge.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 16))
            .onChange(of: keyboardFocused) { _, focused in if !focused { pointerActivated = false } }
            .onKeyPress(keys: [.space, .return]) { _ in pointerActivated = false; action(); return .handled }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

extension View {
    @ViewBuilder
    func companionCard(height: CGFloat? = nil, padding: CGFloat? = nil) -> some View {
        modifier(CompanionCardModifier(height: height, inset: padding))
    }
}

private struct CompanionCardModifier: ViewModifier {
    var height: CGFloat?
    var inset: CGFloat?
    @Environment(\.islandGlass) private var glass
    @Environment(\.workspaceGlass) private var workspace
    func body(content: Content) -> some View {
        let padding: CGFloat = inset ?? (workspace ? WorkspaceMetrics.cardInset : !glass ? 22 : 16)
        let sized = content.frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: height.map { max(0, $0 - padding * 2) }, alignment: .topLeading).padding(padding)
        if workspace {
            // Workspace pages use the iPhone app's cards: contained, rounded, quiet.
            content.frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: height.map { max(0, $0 - (inset ?? 20) * 2) }, alignment: .topLeading)
                .padding(inset ?? 20).dashCard()
        }
        else if glass { sized.modifier(IslandControlSurface()) }
        else { sized.background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: WorkspaceMetrics.cardRadius)) }
    }
}

/// A character on a quiet neutral plate with a 1 pt rim, so near-black bodies keep a
/// silhouette on dark surfaces. The agent-colored ring is drawn outside the plate with
/// a gap, and only while that agent is speaking (spec §3.4). The slot for the ring is
/// always reserved, so nothing shifts when it appears.
struct AvatarView: View {
    let persona: LocalChatPersona
    var size: CGFloat = 28
    var speaking = false
    var animates = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var plate: Color { scheme == .dark ? Color(red: 48 / 255, green: 48 / 255, blue: 48 / 255) : Color(red: 237 / 255, green: 237 / 255, blue: 240 / 255) }
    private var rim: Color { scheme == .dark ? CompanionStyle.edge.opacity(0.45) : Color.black.opacity(0.5) }
    private var ringWidth: CGFloat { contrast == .increased ? 3.5 : 2.5 }
    var body: some View {
        let slot: CGFloat = 6
        ZStack {
            Circle().strokeBorder(CompanionStyle.agent(persona), lineWidth: ringWidth)
                .opacity(speaking ? 1 : 0)
                .frame(width: size + 3 + ringWidth * 2, height: size + 3 + ringWidth * 2)
            Circle().fill(plate).frame(width: size, height: size)
                .overlay { Circle().strokeBorder(rim, lineWidth: 1) }
                .overlay { CompanionCharacter(size: size * 0.92, avatar: persona.avatar, animates: animates) }
        }
        .frame(width: size + slot * 2, height: size + slot * 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(persona.title)
        .help(persona.title)
    }
}

extension View {
    /// The agent who owns a card peeks over its top edge: head and eyes above the line,
    /// two little hands gripping the border, a few motion ticks in their colour.
    /// One component for the app, the menu bar widget and the island (a HeyChomp signature).
    func perched(_ persona: LocalChatPersona, animates: Bool = false, size: CGFloat = 48, enabled: Bool = true) -> some View {
        modifier(PerchedOverlay(persona: persona, animates: animates, size: size, enabled: enabled))
    }
}

/// In the main window (dashboard look) cards stay quiet; the peeks live in the island and menu.
private struct PerchedOverlay: ViewModifier {
    let persona: LocalChatPersona
    let animates: Bool
    let size: CGFloat
    let enabled: Bool
    @Environment(\.workspaceGlass) private var workspace
    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if enabled && !workspace {
                PeekingCharacter(persona: persona, animates: animates, size: size)
                    // The peek's bottom (the hands' line) sits on the card's top edge.
                    .offset(x: -16, y: -PeekingCharacter.edge(size))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A teammate peeking over an edge (illustrated assets `Peek-<persona>`).
/// Every asset shares one geometry: 480×340 at 2x, the edge at row 250, body width 330.
struct PeekingCharacter: View {
    let persona: LocalChatPersona
    var animates = false
    /// Roughly the width of the head, in points.
    var size: CGFloat = 48
    @State private var popped: Bool
    init(persona: LocalChatPersona, animates: Bool = false, size: CGFloat = 48) {
        self.persona = persona; self.animates = animates; self.size = size
        // Without motion the peek is simply there; only an animated one pops in.
        _popped = State(initialValue: !animates)
    }
    static func width(_ size: CGFloat) -> CGFloat { size * 1.6 }
    static func height(_ size: CGFloat) -> CGFloat { width(size) * 340 / 480 }
    /// Distance from the view's top to the edge the hands hold on to.
    static func edge(_ size: CGFloat) -> CGFloat { height(size) * 250 / 340 }
    var body: some View {
        Image("Peek-\(persona.rawValue)")
            .resizable().interpolation(.high)
            .frame(width: Self.width(size), height: Self.height(size))
            .offset(y: popped ? 0 : size * 0.18)
            .opacity(popped ? 1 : 0)
            .onAppear {
                guard animates else { popped = true; return }
                withAnimation(.spring(duration: 0.45, bounce: 0.35)) { popped = true }
            }
    }
}

/// A marca do app: o Chomp apoiado na borda, como no ícone.
struct ChompMark: View {
    var size: CGFloat = 36
    var body: some View {
        // Na arte, a borda fica na linha 250 de 340 e o corpo tem 330 dos 480 de largura.
        let width = size * 1.24, height = width * 340 / 480, edge = size * 0.72
        ZStack(alignment: .top) {
            Color(red: 0.09, green: 0.11, blue: 0.12)
            RadialGradient(colors: [Color(red: 0.17, green: 0.45, blue: 0.34), .clear], center: .init(x: 0.5, y: 0.45), startRadius: 0, endRadius: size * 0.62)
            Color(red: 0.07, green: 0.43, blue: 0.30).frame(height: size - edge).offset(y: edge)
            Image("Peek-sig").resizable().interpolation(.high).frame(width: width, height: height).offset(y: edge - height * 250 / 340)
        }
        .frame(width: size, height: size, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// A teammate says something in a speech bubble: used for empty states and hints, so
/// quiet screens still feel like the team is there.
/// Placeholder bars shown while real content loads, so a card never opens blank or as a lone "Loading…".
struct SkeletonLines: View {
    var lines = 2
    var height: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    var body: some View {
        VStack(alignment: .leading, spacing: height) {
            ForEach(0..<lines, id: \.self) { index in
                Capsule().fill(CompanionStyle.edge.opacity(pulse ? 0.15 : 0.07))
                    .frame(maxWidth: index == lines - 1 && lines > 1 ? 150 : .infinity).frame(height: height)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } } }
        .accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }
}

struct OwnerSays: View {
    let persona: LocalChatPersona
    let text: LocalizedStringKey
    var compact = false
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            CompanionCharacter(size: compact ? 26 : 34, avatar: persona.avatar, animates: false)
                .frame(width: compact ? 30 : 40, height: compact ? 26 : 34)
                .accessibilityHidden(true)
            Text(text).font(.system(size: compact ? 11 : 12.5)).foregroundStyle(CompanionStyle.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, compact ? 6 : 9)
                .background { ChompSpeechBubble().fill(CompanionStyle.edge.opacity(0.06)) }
                .overlay { ChompSpeechBubble().stroke(CompanionStyle.edge.opacity(0.14), lineWidth: 0.75) }
        }
        .padding(.vertical, 4)
    }
}

/// A titled group on a tool page: quiet card, generous spacing (Things-like), our neutrals.
struct ToolGroup<Content: View>: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey? = nil
    /// Ao lado de outro cartão: ocupa a altura do maior.
    var fills = false
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 20, weight: .light)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
            }
            content
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading).dashCard()
    }
}

/// A switch row with its status line underneath, for tool settings.
struct ToolToggleRow: View {
    let title: LocalizedStringKey
    var status: LocalizedStringKey? = nil
    @Binding var isOn: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13))
                if let status { Text(status).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
        }
    }
}

// MARK: - The iPhone app's language, on the Mac

/// A rounded glass card: Liquid Glass on macOS 26, a translucent material before it,
/// a light rim on the top edge, and an opaque fill when transparency is reduced.
struct HeyCardSurface: View {
    var radius: CGFloat = 18
    var liveGlass = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // A frosted look without a live blur per card: pages hold dozens of cards and a
        // backdrop sample for each one made long pages (Ajustes) stutter while scrolling.
        // Live Liquid Glass stays on the few chrome surfaces (`liveGlass: true`).
        Group {
            if reduceTransparency {
                shape.fill(CompanionStyle.surface)
            } else if liveGlass, #available(macOS 26, *) {
                shape.fill(CompanionStyle.surface.opacity(scheme == .dark ? 0.35 : 0.45)).glassEffect(.regular, in: shape)
            } else {
                // Static glass: a translucent veil over the black floor (live blur only on chrome).
                shape.fill(LinearGradient(colors: [CompanionStyle.veilTop, CompanionStyle.veilBottom], startPoint: .top, endPoint: .bottom))
            }
        }
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [CompanionStyle.rimTop, CompanionStyle.rimBottom],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.06), radius: 10, y: 5)
    }
}

extension View {
    func heyCard(padding: CGFloat = 16, radius: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).glassPanel(radius: radius)
    }
}

/// A teammate's face in a soft disc of their own color (team cards and profile).
struct AgentDisc: View {
    let persona: LocalChatPersona
    var size: CGFloat = 86
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let tint = CompanionStyle.agent(persona)
        Circle()
            .fill(RadialGradient(colors: [CompanionStyle.edge.opacity(scheme == .dark ? 0.16 : 0.10), CompanionStyle.edge.opacity(0.04), CompanionStyle.edge.opacity(0.01)],
                                 center: UnitPoint(x: 0.5, y: 0.62), startRadius: 0, endRadius: size * 0.55))
            .overlay { AgentPortrait(persona: persona, size: size) }
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(tint.opacity(0.85), lineWidth: max(1.5, size * 0.025)) }
            .frame(width: size, height: size)
            .accessibilityLabel(persona.title)
    }
}

/// The vector character, the same file the iPhone and the Watch use. Small sizes use the face alone.
struct AgentPortrait: View {
    let persona: LocalChatPersona
    let size: CGFloat
    private var name: String { persona == .sig ? "chomp" : persona.rawValue }
    var body: some View { artwork.frame(width: size, height: size) }
    @ViewBuilder private var artwork: some View {
        if let image = NSImage(named: (size >= 40 ? "Agente-" : "Rosto-") + name) {
            Image(nsImage: image).resizable().scaledToFit().padding(size * 0.11)
        } else {
            // Checks and previews run without the app's asset catalog.
            Image(nsImage: CompanionArtwork.portrait(for: persona.avatar)).resizable().interpolation(.high).scaledToFit()
                .padding(size * 0.11).offset(y: size * 0.08)
        }
    }
}

/// A round avatar with a ring in the teammate's color and a status dot.
struct AgentRingAvatar: View {
    let persona: LocalChatPersona
    var size: CGFloat = 50
    /// `nil` hides the status dot.
    var working: Bool? = nil
    var body: some View {
        Circle().fill(Color(red: 0.067, green: 0.067, blue: 0.075))
            .overlay { AgentPortrait(persona: persona, size: size) }
            .clipShape(Circle())
            .padding(max(2, size * 0.06))
            .overlay { Circle().strokeBorder(CompanionStyle.agent(persona), lineWidth: size > 36 ? 2 : 1.5) }
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                if let working {
                    Circle().fill(working ? CompanionStyle.accent : Color.gray)
                        .frame(width: size * 0.26, height: size * 0.26)
                        .overlay { Circle().stroke(CompanionStyle.background, lineWidth: 2.5) }
                }
            }
            .accessibilityLabel(persona.title)
    }
}

/// The shape of every chip, tab and button: rounded corners that follow the height, never a pill.
struct SoftRect: InsettableShape {
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let area = rect.insetBy(dx: inset, dy: inset)
        return Path(roundedRect: area, cornerRadius: min(14, area.height * 0.32), style: .continuous)
    }
    func inset(by amount: CGFloat) -> SoftRect { SoftRect(inset: inset + amount) }
}

/// A small status chip: mint while someone is on it, neutral when free.
struct StatusPill: View {
    let text: LocalizedStringKey
    var on = false
    var body: some View {
        Text(text).font(.system(size: 10, weight: .semibold))
            .foregroundStyle(on ? CompanionStyle.accentOnFill : CompanionStyle.muted)
            .padding(.horizontal, 8).frame(height: 18)
            .background(on ? AnyShapeStyle(CompanionStyle.accent) : AnyShapeStyle(CompanionStyle.edge.opacity(0.08)), in: SoftRect())
    }
}

/// The "Ask Chomp" bar: a plus, the prompt and a mint microphone.
struct AskChompBar: View {
    let prompt: LocalizedStringKey
    let type: () -> Void
    let speak: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.muted)
            Text(prompt).font(.system(size: 14)).foregroundStyle(CompanionStyle.muted)
            Spacer(minLength: 8)
            Button(action: speak) {
                Image(systemName: "mic.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.accentOnFill)
                    .frame(width: 30, height: 30).background(CompanionStyle.accent, in: Circle())
            }.buttonStyle(.plain).focusEffectDisabled().help(Text("Talk to Chomp"))
        }
        .padding(.leading, 16).padding(.trailing, 6).frame(height: 44)
        .background(SoftRect().fill(CompanionStyle.surface))
        .overlay { SoftRect().strokeBorder(CompanionStyle.edge.opacity(0.08), lineWidth: 0.5) }
        .contentShape(SoftRect())
        .onTapGesture(perform: type)
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// The island's version of a card: the same frosted surface, a little tighter.
    func islandCard() -> some View { heyCard(padding: 14, radius: 18) }
}

// MARK: - Premium dashboard kit (01/12, reference "Pinea")

extension View {
    /// A floating glass panel over the black floor. Live Liquid Glass on macOS 26 for the few
    /// large chrome panels; a static translucent veil elsewhere (and in renders).
    func glassPanel(radius: CGFloat = 24, live: Bool = false) -> some View {
        modifier(GlassPanelModifier(radius: radius, live: live))
    }
    /// Panels arrive one after another: 8 pt rise and a fade, 25 ms apart.
    func cascade(_ index: Int) -> some View { modifier(CascadeArrival(index: index)) }
}

struct GlassPanelModifier: ViewModifier {
    var radius: CGFloat
    var live: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.islandPreview) private var preview
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            Group {
                if reduceTransparency { shape.fill(CompanionStyle.surface) }
                else if live && !preview, #available(macOS 26, *) { shape.fill(CompanionStyle.edge.opacity(0.03)).glassEffect(.regular, in: shape) }
                else { shape.fill(LinearGradient(colors: [CompanionStyle.veilTop, CompanionStyle.veilBottom], startPoint: .top, endPoint: .bottom)) }
            }
            .overlay { shape.strokeBorder(LinearGradient(colors: [CompanionStyle.rimTop, CompanionStyle.rimBottom], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
        }
    }
}

struct CascadeArrival: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandPreview) private var preview
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown || preview ? 1 : 0).offset(y: shown || preview || reduceMotion ? 0 : 8)
            .onAppear {
                guard !preview else { return }
                withAnimation(reduceMotion ? InterfaceMotion.feedback : InterfaceMotion.arrival.delay(Double(index) * InterfaceMotion.stagger)) { shown = true }
            }
    }
}

/// A number that rolls digit by digit up to its value when it appears or changes.
struct CountingNumber: View {
    let value: Double
    var decimals = 0
    var size: CGFloat = 48
    var unit: String? = nil
    /// Large values as "1,4 mi" / "1.4M" so any number fits the tile.
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandPreview) private var preview
    @State private var shown: Double = 0
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Group {
                if compact { Text(preview ? value : shown, format: .number.notation(.compactName).precision(.fractionLength(0...1))) }
                else { Text(preview ? value : shown, format: .number.precision(.fractionLength(decimals)).grouping(.automatic)) }
            }
                .font(.system(size: size, weight: .thin)).monospacedDigit()
                .contentTransition(.numericText(value: shown))
                .lineLimit(1).minimumScaleFactor(0.3)
                .layoutPriority(1)
            if let unit { Text(unit).font(.system(size: size * 0.34, weight: .regular)).foregroundStyle(CompanionStyle.muted).lineLimit(1).fixedSize() }
        }
        .foregroundStyle(CompanionStyle.ink)
        .onAppear { roll(to: value) }
        .onChange(of: value) { _, new in roll(to: new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(value, format: .number.precision(.fractionLength(decimals))) + Text(unit.map { " \($0)" } ?? ""))
    }
    private func roll(to target: Double) {
        if preview || reduceMotion { shown = target; return }
        withAnimation(.smooth(duration: 0.9)) { shown = target }
    }
}

/// A small status capsule in the accent ("No ritmo", "Subindo").
struct DashChip: View {
    let text: String
    var on = true
    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? CompanionStyle.accent : CompanionStyle.muted)
            .padding(.horizontal, 10).frame(height: 24)
            .background((on ? CompanionStyle.accent : CompanionStyle.edge).opacity(on ? 0.13 : 0.06), in: SoftRect())
    }
}

/// A round glass icon button (bell, expand ↗, more ⋯).
struct GlassIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 34
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.38, weight: .medium)).foregroundStyle(CompanionStyle.ink.opacity(0.9))
                .frame(width: size, height: size)
                .background(Circle().fill(CompanionStyle.edge.opacity(hovered ? 0.14 : 0.08)))
                .overlay { Circle().strokeBorder(CompanionStyle.edge.opacity(0.14), lineWidth: 1) }
        }
        .buttonStyle(PressScale()).focusEffectDisabled()
        .onHover { hovered = $0 }
        .help(label).accessibilityLabel(label)
    }
}

/// Buttons sink a little while pressed and spring back (interruptible).
struct PressScale: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        // Squash while pressed, stretch back past rest and settle (squash & stretch, follow-through).
        configuration.label
            .scaleEffect(x: configuration.isPressed && !reduceMotion ? 1.03 : 1, y: configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.32, bounce: 0.5), value: configuration.isPressed)
    }
}

/// A gauge on a 240° arc with fine ticks, filling up to its value.
struct ArcGauge: View {
    /// 0...1, or nil for "no data".
    let fraction: Double?
    let caption: String
    var size: CGFloat = 150
    var emptyText = tr("Sem leitura", "No reading")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandPreview) private var preview
    @State private var drawn: Double = 0
    private let span = 0.667
    var body: some View {
        ZStack {
            ForEach(0..<41, id: \.self) { tick in
                Capsule().fill(CompanionStyle.edge.opacity(tick % 5 == 0 ? 0.35 : 0.16))
                    .frame(width: 1, height: tick % 5 == 0 ? 9 : 5)
                    .offset(y: -size / 2 - 8)
                    .rotationEffect(.degrees(-120 + Double(tick) * 6))
            }
            Circle().trim(from: 0, to: span).stroke(CompanionStyle.edge.opacity(0.08), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(150))
            Circle().trim(from: 0, to: span * (preview ? min(max(fraction ?? 0, 0), 1) : drawn)).stroke(CompanionStyle.accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(150))
                .shadow(color: CompanionStyle.accent.opacity(0.45), radius: 8)
            Group {
                if let fraction { CountingNumber(value: fraction * 100, size: size * 0.24, unit: "%") }
                else { Text(emptyText).font(.system(size: max(11, size * 0.09))).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).frame(width: size * 0.62) }
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            // The caption sits in the arc's open gap, below the stroke, never on it.
            Text(caption).font(.system(size: 9.5, weight: .medium)).tracking(1.2).foregroundStyle(CompanionStyle.muted)
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: size * 0.78).offset(y: 2)
        }
        .padding(.bottom, 4)
        .onAppear { fill() }
        .onChange(of: fraction) { _, _ in fill() }
    }
    private func fill() {
        let target = min(max(fraction ?? 0, 0), 1)
        if preview || reduceMotion { drawn = target; return }
        drawn = 0
        withAnimation(.spring(duration: 1.1, bounce: 0.1).delay(0.15)) { drawn = target }
    }
}

/// A KPI tile: grey label and tiny icon, a big thin number with its unit, a chip, a small chart.
struct KPITile<Chart: View>: View {
    let label: String
    let symbol: String
    let value: Double?
    var decimals = 0
    var unit: String? = nil
    var text: String? = nil
    var chip: String? = nil
    var chipOn = true
    /// While the first reading is on its way: the tile's own shape in grey (no "Loading…").
    var loading = false
    /// Shown instead of a lone dash when there is nothing to count yet.
    var emptyText = "Nada ainda"
    var minHeight: CGFloat = 200
    var compact = false
    @ViewBuilder var chart: Chart
    @State private var hovered = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(CompanionStyle.muted)
            }
            if loading {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CompanionStyle.edge.opacity(0.07)).frame(width: 110, height: 40).padding(.vertical, 4)
                Spacer(minLength: 0)
                SkeletonLines(lines: 2, height: 8)
            } else {
            HStack(alignment: .center) {
                if let text { Text(text).font(.system(size: 44, weight: .thin)).monospacedDigit().foregroundStyle(CompanionStyle.ink).lineLimit(1).minimumScaleFactor(0.3) }
                else if let value { CountingNumber(value: value, decimals: decimals, size: 44, unit: unit, compact: compact) }
                else { Text(emptyText).font(.system(size: 20, weight: .light)).foregroundStyle(CompanionStyle.muted).frame(height: 52, alignment: .center) }
                Spacer(minLength: 6)
                if let chip { DashChip(text: chip, on: chipOn).fixedSize() }
            }
            Spacer(minLength: 0)
            chart
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .animation(.smooth(duration: 0.35), value: loading)
        .glassPanel(radius: 20)
        .scaleEffect(hovered ? 1.012 : 1)
        .shadow(color: .black.opacity(hovered ? 0.5 : 0), radius: 18, y: 10)
        .animation(.spring(duration: 0.3, bounce: 0.2), value: hovered)
        .onHover { hovered = $0 }
    }
}

// MARK: - Minimal charts with their own entrance motion

/// A soft area sparkline that draws itself from left to right.
struct AreaSpark: View {
    let values: [Double]
    var height: CGFloat = 70
    /// The curve is quiet (white); only "now" (the last point) is in the accent.
    var highlightsLast = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandPreview) private var preview
    @State private var drawn: CGFloat = 0
    var body: some View {
        GeometryReader { proxy in
            let points = Self.points(values, in: proxy.size)
            ZStack {
                Self.area(points, height: proxy.size.height)
                    .fill(LinearGradient(colors: [CompanionStyle.edge.opacity(0.14), CompanionStyle.edge.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .mask(alignment: .leading) { Rectangle().frame(width: proxy.size.width * (preview ? 1 : drawn)) }
                Self.line(points).trim(from: 0, to: preview ? 1 : drawn)
                    .stroke(CompanionStyle.edge.opacity(values.allSatisfy({ $0 == 0 }) ? 0.18 : 0.7), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                if highlightsLast, let last = points.last, values.contains(where: { $0 > 0 }) {
                    Circle().fill(CompanionStyle.accent).frame(width: 9, height: 9)
                        .overlay { Circle().stroke(CompanionStyle.background, lineWidth: 2) }
                        .shadow(color: CompanionStyle.accent.opacity(0.7), radius: 6)
                        .position(last).opacity(preview || drawn >= 1 ? 1 : 0)
                }
            }
        }
        .frame(height: height)
        .onAppear {
            if preview || reduceMotion { drawn = 1 } else { withAnimation(.easeOut(duration: 1.1).delay(0.2)) { drawn = 1 } }
        }
        .accessibilityHidden(true)
    }
    static func points(_ values: [Double], in size: CGSize) -> [CGPoint] {
        let data = values.count > 1 ? values : [0, values.first ?? 0]
        let top = max(data.max() ?? 1, 1)
        return data.enumerated().map { index, value in
            CGPoint(x: size.width * CGFloat(index) / CGFloat(data.count - 1), y: size.height - 4 - (size.height - 10) * CGFloat(value / top))
        }
    }
    static func line(_ points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for (previous, point) in zip(points, points.dropFirst()) {
                let mid = (previous.x + point.x) / 2
                path.addCurve(to: point, control1: CGPoint(x: mid, y: previous.y), control2: CGPoint(x: mid, y: point.y))
            }
        }
    }
    static func area(_ points: [CGPoint], height: CGFloat) -> Path {
        var path = line(points)
        if let last = points.last, let first = points.first {
            path.addLine(to: CGPoint(x: last.x, y: height)); path.addLine(to: CGPoint(x: first.x, y: height)); path.closeSubpath()
        }
        return path
    }
}

/// Lollipops (one per agent) under a dashed "max" line; the highlighted one is in the accent.
struct Lollipops: View {
    let values: [Double]
    /// One small face per lollipop (their colour only in the ring).
    let faces: [LocalChatPersona]
    var highlight: Int? = nil
    var height: CGFloat = 76
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandPreview) private var preview
    @State private var grown = false
    var body: some View {
        let top = max(values.max() ?? 1, 1)
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Path { path in path.move(to: .zero); path.addLine(to: CGPoint(x: 1000, y: 0)) }
                    .stroke(CompanionStyle.edge.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .frame(height: 1).clipped()
                Text(verbatim: tr("Máx \(Int(top))", "Max \(Int(top))")).font(.system(size: 10, weight: .medium)).foregroundStyle(CompanionStyle.background)
                    .padding(.horizontal, 5).frame(height: 16).background(CompanionStyle.edge.opacity(0.85), in: RoundedRectangle(cornerRadius: 4, style: .continuous)).offset(y: -8)
                HStack(alignment: .bottom) {
                    ForEach(values.indices, id: \.self) { index in
                        let on = index == highlight
                        let fraction = max(values[index] / top, 0.12)
                        VStack(spacing: 0) {
                            Circle().fill(on ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.85)).frame(width: on ? 11 : 8, height: on ? 11 : 8)
                                .shadow(color: on ? CompanionStyle.accent.opacity(0.7) : .clear, radius: 6)
                            Rectangle().fill(on ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.55)).frame(width: 1.6)
                        }
                        .frame(height: (height - 6) * (grown || preview ? fraction : 0.05), alignment: .top)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.25).delay(0.15 + Double(index) * 0.05), value: grown)
                    }
                }
            }.frame(height: height)
            HStack { ForEach(faces.indices, id: \.self) { AgentRingAvatar(persona: faces[$0], size: 18).frame(maxWidth: .infinity).help(faces[$0].title) } }
        }
        .onAppear { if preview || reduceMotion { grown = true } else { grown = true } }
        .accessibilityHidden(true)
    }
}

/// Today's events as dots on a dotted 8h–22h line, with "now" marked.
struct DayDots: View {
    let events: [Date]
    var height: CGFloat = 60
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, mid = proxy.size.height / 2
            let x: (Date) -> CGFloat = { date in
                let hour = Double(Calendar.current.component(.hour, from: date)) + Double(Calendar.current.component(.minute, from: date)) / 60
                return w * CGFloat(min(max((hour - 8) / 14, 0), 1))
            }
            ZStack(alignment: .topLeading) {
                ForEach(0..<15, id: \.self) { column in
                    ForEach(0..<3, id: \.self) { row in
                        Circle().fill(CompanionStyle.edge.opacity(0.12)).frame(width: 2.5, height: 2.5)
                            .position(x: w * CGFloat(column) / 14, y: mid + CGFloat(row - 1) * 14)
                    }
                }
                Capsule().fill(CompanionStyle.edge.opacity(0.5)).frame(width: 1.5, height: proxy.size.height * 0.8).position(x: x(.now), y: mid)
                ForEach(events, id: \.self) { date in
                    Circle().fill(date < .now ? CompanionStyle.edge.opacity(0.4) : CompanionStyle.accent).frame(width: 9, height: 9)
                        .shadow(color: CompanionStyle.accent.opacity(date < .now ? 0 : 0.6), radius: 5)
                        .position(x: x(date), y: mid)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Segmented progress ("Passos 3/4"): filled segments in the accent, the current one partial.
struct SegmentedProgress: View {
    let total: Int
    let done: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandPreview) private var preview
    @State private var filled = false
    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CompanionStyle.edge.opacity(0.07))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(LinearGradient(colors: [CompanionStyle.accent.opacity(0.75), CompanionStyle.accent], startPoint: .leading, endPoint: .trailing))
                                .frame(width: proxy.size.width * (filled || preview ? (index < done ? 1 : index == done && done > 0 && done < total ? 0.6 : 0) : 0))
                                .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.1).delay(0.2 + Double(index) * 0.08), value: filled)
                        }
                    }
                    .frame(height: 30)
            }
        }
        .onAppear { filled = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) / \(total)")
    }
}

/// A speech bubble whose tail points left, back at whoever is talking.
struct ChompSpeechBubble: Shape {
    func path(in rect: CGRect) -> Path {
        var path = RoundedRectangle(cornerRadius: 14, style: .continuous).path(in: rect)
        let y = min(rect.midY, rect.minY + 24)
        path.move(to: CGPoint(x: rect.minX + 0.5, y: y - 6))
        path.addQuadCurve(to: CGPoint(x: rect.minX - 7, y: y + 3), control: CGPoint(x: rect.minX - 1, y: y))
        path.addQuadCurve(to: CGPoint(x: rect.minX + 0.5, y: y + 5), control: CGPoint(x: rect.minX - 2, y: y + 5))
        path.closeSubpath()
        return path
    }
}
