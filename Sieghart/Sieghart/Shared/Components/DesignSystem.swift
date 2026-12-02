import AppKit
import SwiftUI

// HeyChomp visual system v6 "Gelo" (01/12/2026); see
// Design/Concepts/redesign-minimalista-2026-12-01/. Graphite with ice blue, one
// accent per appearance, glass cards. The characters are the only colour in the
// window: an agent's own colour is a ring around their face, nothing else.
enum CompanionStyle {
    static let notchBlack = Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)
    static let background = adaptive(dark: (11, 17, 23), light: (230, 236, 242))
    static let surface = adaptive(dark: (22, 31, 41), light: (248, 250, 252))
    static let separator = adaptive(dark: (34, 46, 58), light: (212, 221, 230))
    /// Ice: #A9D4F5 dark, #3472A8 light. Fills, switches, progress, charts and focus only.
    static let accent = adaptive(dark: (169, 212, 245), light: (52, 114, 168), contrastDark: (205, 232, 252), contrastLight: (30, 82, 128))
    /// Label on an accent fill (11:1 dark, 5.2:1 light).
    static let accentOnFill = adaptive(dark: (8, 24, 38), light: (255, 255, 255), contrastDark: (4, 14, 24), contrastLight: (255, 255, 255))
    static let accentInk = adaptive(dark: (226, 234, 242), light: (24, 36, 50))
    /// Small metadata: 6.1:1 on the dark floor, 5.0:1 on the light floor.
    static let muted = adaptive(dark: (127, 144, 162), light: (86, 101, 117), contrastDark: (176, 190, 204), contrastLight: (52, 64, 78))
    static let sidebar = adaptive(dark: (14, 20, 28), light: (238, 243, 248))
    /// Losses and overruns: a quiet rose, text only, never a fill.
    static let negative = adaptive(dark: (236, 160, 168), light: (168, 52, 66))
    static let ink = adaptive(dark: (238, 244, 250), light: (18, 32, 48))
    static let edge = adaptive(dark: (200, 225, 255), light: (20, 40, 60))
    /// Off-state outline and knob of switches (3:1 non-text on every floor).
    static let controlStroke = adaptive(dark: (112, 130, 150), light: (112, 126, 142), contrastDark: (160, 176, 192), contrastLight: (72, 86, 100))
    /// Light/dark pair, with optional Increase Contrast variants (spec §2.3 and §7).
    private static func adaptive(dark: (Double, Double, Double), light: (Double, Double, Double),
                                 contrastDark: (Double, Double, Double)? = nil, contrastLight: (Double, Double, Double)? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]).map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
            let increased = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let rgb = isDark ? (increased ? contrastDark ?? dark : dark) : (increased ? contrastLight ?? light : light)
            return NSColor(srgbRed: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: 1)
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
    static let contentWidth: CGFloat = 1080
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
    static let section = Font.system(size: 13, weight: .semibold)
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
            Text(title).font(.system(size: 28, weight: .light)).tracking(-0.4)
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        let strength = scheme == .dark ? 0.20 : 0.35
        ZStack {
            CompanionStyle.background
            if !reduceTransparency {
                GeometryReader { proxy in
                    let w = proxy.size.width, h = proxy.size.height
                    ZStack {
                        // A frost texture, barely there, like the reference's photographic floor.
                        Image("Weather-frost").resizable().interpolation(.medium).scaledToFill()
                            .frame(width: w * 1.1, height: h * 1.1).position(x: w * 0.55, y: h * 0.5)
                            .saturation(0.35).blur(radius: 6)
                            .opacity(scheme == .dark ? 0.10 : 0.16)
                            .blendMode(scheme == .dark ? .screen : .softLight)
                        // Radial glows rather than blurred shapes: they stay soft in every renderer.
                        glow((scheme == .dark ? CompanionStyle.accent : Color.white).opacity(strength), radius: w * 0.5).position(x: w * 0.78, y: -h * 0.05)
                        glow(CompanionStyle.accent.opacity(strength * 0.5), radius: w * 0.42).position(x: w * 0.05, y: h * 1.05)
                    }.clipped()
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private func glow(_ color: Color, radius: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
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
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        label.font(.system(size: compact ? 12 : 13, weight: .medium))
            .padding(.horizontal, compact ? 10 : 14).padding(.vertical, compact ? 4 : 6)
            .frame(minHeight: compact ? 24 : 28)
            .foregroundStyle(primary ? CompanionStyle.accentOnFill : CompanionStyle.ink)
            .background(primary ? CompanionStyle.accent : CompanionStyle.edge.opacity(hovered ? 0.10 : 0.06), in: shape)
            .overlay { if contrast == .increased { shape.strokeBorder(CompanionStyle.edge.opacity(0.6), lineWidth: 1).allowsHitTesting(false) } }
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
            .background(keyboardFocused && !pointerActivated ? .white.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 16))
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
                .frame(height: height.map { max(0, $0 - (inset ?? 16) * 2) }, alignment: .topLeading)
                .padding(inset ?? 16)
                .background(HeyCardSurface(radius: 18))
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
    private var rim: Color { scheme == .dark ? Color.white.opacity(0.45) : Color.black.opacity(0.5) }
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
        overlay(alignment: .topTrailing) {
            if enabled {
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
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Section label in small capitals above a grouped card, like a settings pane.
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 10.5, weight: .semibold)).textCase(.uppercase).tracking(0.4).foregroundStyle(CompanionStyle.muted)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
            }.padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HeyCardSurface(radius: 14))
        }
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
                Text(title).font(.system(size: 13, weight: .medium))
                if let status { Text(status).font(WorkspaceTypography.caption).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }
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
                shape.fill(LinearGradient(colors: [CompanionStyle.surface.opacity(scheme == .dark ? 0.78 : 0.82), CompanionStyle.surface.opacity(scheme == .dark ? 0.62 : 0.70)],
                                          startPoint: .top, endPoint: .bottom))
            }
        }
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [CompanionStyle.edge.opacity(scheme == .dark ? 0.16 : 0.10), CompanionStyle.edge.opacity(scheme == .dark ? 0.06 : 0.05)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.04), radius: 14, y: 6)
    }
}

extension View {
    func heyCard(padding: CGFloat = 16, radius: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).background(HeyCardSurface(radius: radius))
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
            .overlay {
                Image(nsImage: CompanionArtwork.portrait(for: persona.avatar)).resizable().interpolation(.high).scaledToFit()
                    .padding(size * 0.11).offset(y: size * 0.1)
            }
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(tint.opacity(0.85), lineWidth: max(1.5, size * 0.025)) }
            .frame(width: size, height: size)
            .accessibilityLabel(persona.title)
    }
}

/// A round avatar with a ring in the teammate's color and a status dot.
struct AgentRingAvatar: View {
    let persona: LocalChatPersona
    var size: CGFloat = 50
    /// `nil` hides the status dot.
    var working: Bool? = nil
    var body: some View {
        Circle().fill(CompanionStyle.background)
            .overlay {
                Image(nsImage: CompanionArtwork.portrait(for: persona.avatar)).resizable().interpolation(.high).scaledToFit()
                    .scaleEffect(1.12).offset(y: size * 0.08)
            }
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

/// A small status capsule: mint while someone is on it, neutral when free.
struct StatusPill: View {
    let text: LocalizedStringKey
    var on = false
    var body: some View {
        Text(text).font(.system(size: 10, weight: .semibold))
            .foregroundStyle(on ? CompanionStyle.accentOnFill : CompanionStyle.muted)
            .padding(.horizontal, 8).frame(height: 18)
            .background(on ? AnyShapeStyle(CompanionStyle.accent) : AnyShapeStyle(CompanionStyle.edge.opacity(0.08)), in: Capsule())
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
        .background(Capsule().fill(CompanionStyle.surface))
        .overlay { Capsule().strokeBorder(CompanionStyle.edge.opacity(0.08), lineWidth: 0.5) }
        .contentShape(Capsule())
        .onTapGesture(perform: type)
        .accessibilityElement(children: .contain)
    }
}

/// The iPhone app's large capsule button: mint for the main step, neutral otherwise.
struct CapsuleActionStyle: ButtonStyle {
    var primary = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? CompanionStyle.accentOnFill : CompanionStyle.ink)
            .padding(.horizontal, 22).frame(minWidth: primary ? 150 : 0, minHeight: 38)
            .background(primary ? AnyShapeStyle(CompanionStyle.accent) : AnyShapeStyle(CompanionStyle.edge.opacity(0.08)), in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(InterfaceMotion.feedback, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

extension View {
    /// The island's version of a card: the same frosted surface, a little tighter.
    func islandCard() -> some View { heyCard(padding: 14, radius: 18) }
}
