import AppKit
import SwiftUI

/// A peça que fica à vista quando o companheiro não mora no notch: a bolha ou a alça da borda.
/// Nunca toma o foco; clique, arraste, segurar e botão direito chegam por aqui.
@MainActor final class CompanionAccessory {
    var onHover: ((Bool) -> Void)?
    var onClick: (() -> Void)?
    var onTalk: ((Bool) -> Void)?
    var menu: (() -> NSMenu)?
    var fileTarget: ((FileDropTargetView) -> Void)?
    private var panel: HoverZonePanel?
    private var guides: [NSPanel] = []
    private var shown: CompanionPlacement?
    private var area = CGRect.zero
    private let defaults: UserDefaults
    init(defaults: UserDefaults) { self.defaults = defaults }

    static let handle = CGSize(width: 14, height: 72)
    var frame: CGRect? { panel.flatMap { $0.isVisible ? $0.frame : nil } }
    var spot: BubbleSpot {
        get { defaults.string(forKey: "companion.bubbleSpot").flatMap(BubbleSpot.init(rawValue:)) ?? .bottomRight }
        set { defaults.set(newValue.rawValue, forKey: "companion.bubbleSpot") }
    }

    func show(_ placement: CompanionPlacement, in area: CGRect, level: NSWindow.Level, notch: NotchWidgetViewModel) {
        guard placement == .bubble || placement == .side else { hide(); return }
        let moved = self.area != area
        self.area = area
        if shown != placement { hide() }
        if panel == nil { panel = make(placement, notch: notch); shown = placement; place(placement) }
        else if moved { place(placement) }
        panel?.level = level
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil); panel = nil; shown = nil
        guides.forEach { $0.orderOut(nil) }; guides = []
    }

    private func place(_ placement: CompanionPlacement) {
        let size = placement == .bubble ? CGSize(width: BubbleSpot.size, height: BubbleSpot.size) : Self.handle
        let origin = placement == .bubble ? spot.origin(in: area) : CGPoint(x: area.maxX - size.width, y: area.midY - size.height / 2)
        panel?.setFrame(CGRect(origin: origin, size: size), display: true)
    }

    private func make(_ placement: CompanionPlacement, notch: NotchWidgetViewModel) -> HoverZonePanel {
        let panel = HoverZonePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = placement == .bubble
        panel.isFloatingPanel = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = AccessoryView()
        let content = placement == .bubble ? AnyView(CompanionBubble(notch: notch)) : AnyView(CompanionSideHandle(notch: notch))
        let host = NSHostingView(rootView: content.environment(\.colorScheme, .dark))
        host.autoresizingMask = [.width, .height]; host.sizingOptions = []
        view.addSubview(host)
        view.onHover = { [weak self] in self?.onHover?($0) }
        view.onClick = { [weak self] in self?.onClick?() }
        view.onHold = { [weak self] in self?.onTalk?($0) }
        view.menuProvider = { [weak self] in self?.menu?() }
        if placement == .bubble {
            view.onDrag = { [weak self] offset in self?.drag(offset) }
            view.onDrop = { [weak self] in self?.drop() }
        }
        fileTarget?(view)
        panel.contentView = view
        return panel
    }

    private func drag(_ offset: CGSize) {
        guard let panel else { return }
        if guides.isEmpty { guides = BubbleSpot.allCases.map(guide) }
        panel.setFrameOrigin(CGPoint(x: panel.frame.minX + offset.width, y: panel.frame.minY + offset.height))
        panel.orderFrontRegardless()
    }

    private func drop() {
        guides.forEach { $0.orderOut(nil) }; guides = []
        guard let panel else { return }
        spot = BubbleSpot.nearest(to: panel.frame.origin, in: area)
        IslandHaptics.shared.play(.alignment)
        let target = CGRect(origin: spot.origin(in: area), size: panel.frame.size)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.setFrame(target, display: true); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22; context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
        }
    }

    /// Os pontos onde a bolha gruda só aparecem durante o arraste.
    private func guide(_ spot: BubbleSpot) -> NSPanel {
        let size = CGSize(width: BubbleSpot.size, height: BubbleSpot.size)
        let guide = HoverZonePanel(contentRect: CGRect(origin: spot.origin(in: area), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        guide.isOpaque = false; guide.backgroundColor = .clear; guide.hasShadow = false; guide.ignoresMouseEvents = true
        guide.isReleasedWhenClosed = false; guide.level = panel?.level ?? .statusBar
        guide.contentView = NSHostingView(rootView: Circle().strokeBorder(CompanionStyle.accent.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .background(Color.black.opacity(0.2), in: Circle()).padding(3))
        guide.orderFrontRegardless()
        return guide
    }
}

final class AccessoryView: FileDropTargetView {
    var onHover: ((Bool) -> Void)?
    var onClick: (() -> Void)?
    var onHold: ((Bool) -> Void)?
    var onDrag: ((CGSize) -> Void)?
    var onDrop: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    static let holdDelay: Duration = .milliseconds(350)
    private var tracking: NSTrackingArea?
    private var start = CGPoint.zero
    private var dragging = false, holding = false
    private var holdTask: Task<Void, Never>?

    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let next = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(next); tracking = next
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation; dragging = false; holding = false
        holdTask?.cancel()
        holdTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.holdDelay)
            guard !Task.isCancelled, let self, !self.dragging else { return }
            self.holding = true; self.onHold?(true)
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard !holding, let onDrag else { return }
        let point = NSEvent.mouseLocation, offset = CGSize(width: point.x - start.x, height: point.y - start.y)
        guard dragging || hypot(offset.width, offset.height) > 4 else { return }
        dragging = true; holdTask?.cancel(); start = point
        onDrag(offset)
    }
    override func mouseUp(with event: NSEvent) {
        holdTask?.cancel()
        if holding { onHold?(false) } else if dragging { onDrop?() } else { onClick?() }
        dragging = false; holding = false
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = menuProvider?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

/// Item de menu com bloco, para os menus nativos do companheiro.
final class ActionMenuItem: NSMenuItem {
    private var handler: (() -> Void)?
    convenience init(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = [], enabled: Bool = true, handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        self.handler = handler; target = self; isEnabled = enabled
    }
    @objc private func run() { handler?() }
}

/// A bolha de vidro: o rosto do Chomp, ou de quem trabalha, e quantos pedidos esperam você.
struct CompanionBubble: View {
    @ObservedObject var notch: NotchWidgetViewModel
    var body: some View {
        let state = notch.snapshot, open = notch.isVisible && notch.presentation != .island
        let person = state.finish?.persona ?? state.people.first ?? .sig
        ZStack {
            Circle().fill(Color.black.opacity(0.62)).background(.ultraThinMaterial, in: Circle())
            if let finish = state.finish, !finish.failed { BubbleArrival(persona: person, animates: notch.movesCharacters).id(finish.id) }
            else { AgentPortrait(persona: person, size: 40) }
            Circle().strokeBorder(open || state.listening ? CompanionStyle.accent : Color.white.opacity(0.18), lineWidth: open || state.listening ? 1.5 : 1)
            if state.finish != nil { Circle().strokeBorder(CompanionStyle.accent, lineWidth: 1.5) }
            if let progress = state.works.first?.progress {
                Circle().trim(from: 0, to: progress).stroke(CompanionStyle.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90)).padding(1)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !state.approvals.isEmpty {
                Text(verbatim: "\(state.approvals.count)").font(.system(size: 10, weight: .bold)).monospacedDigit()
                    .foregroundStyle(CompanionStyle.accentOnFill).frame(width: 18, height: 18).background(CompanionStyle.accent, in: Circle())
            } else if let work = state.works.first, work.progress == nil {
                // Com etapas o anel já conta o andamento; a bolinha em cima dele parecia um defeito.
                Circle().fill(CompanionStyle.accent).frame(width: 8, height: 8).padding(4)
            }
        }
        .opacity(state.isBusy || open || notch.isPointerHovering ? 1 : 0.78)
        .frame(width: BubbleSpot.size, height: BubbleSpot.size)
        .accessibilityElement(children: .ignore).accessibilityLabel(state.finish.map { "\($0.persona.title): \($0.text)" } ?? "HeyChomp").accessibilityAddTraits(.isButton)
    }
}

/// Quem terminou chega na bolha pulando, com um gesto só dele, e depois espera quieto.
struct BubbleArrival: View {
    let persona: LocalChatPersona
    let animates: Bool
    @State private var hops = 0
    static func gesture(_ persona: LocalChatPersona) -> CompanionAnimation {
        switch persona { case .sig: .completed; case .rita: .proud; case .ada: .wink; case .gantt: .happy; case .elinor: .love; case .toni: .dance }
    }
    var body: some View {
        AgentPortrait(persona: persona, size: 40)
            .opacity(0)
            .overlay { IslandActor(persona: persona, animation: hops > 0 && hops < 4 ? Self.gesture(persona) : .idle, size: 44, animates: animates) }
            .keyframeAnimator(initialValue: CGFloat(0), trigger: hops) { view, lift in view.offset(y: -lift) } keyframes: { _ in
                KeyframeTrack { CubicKeyframe(9, duration: 0.16); CubicKeyframe(0, duration: 0.18); CubicKeyframe(5, duration: 0.13); SpringKeyframe(0, duration: 0.3, spring: .bouncy) }
            }
            .task {
                guard animates else { return }
                for hop in 1...4 { hops = hop; try? await Task.sleep(for: .seconds(1.4)); if Task.isCancelled { return } }
            }
    }
}

/// A alça fina na borda direita. Acende quando alguém termina ou espera você.
struct CompanionSideHandle: View {
    @ObservedObject var notch: NotchWidgetViewModel
    var body: some View {
        let state = notch.snapshot, calling = state.finish != nil || !state.approvals.isEmpty
        UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, style: .continuous)
            .fill(Color(white: notch.isPointerHovering ? 0.26 : 0.16))
            .overlay { UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75) }
            .overlay {
                VStack(spacing: 6) {
                    Circle().fill(calling || !state.works.isEmpty ? CompanionStyle.accent : Color.white.opacity(0.25)).frame(width: 6, height: 6)
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.5)).frame(width: 3, height: 20)
                }
            }
            .frame(width: CompanionAccessory.handle.width, height: CompanionAccessory.handle.height)
            .accessibilityElement(children: .ignore).accessibilityLabel("HeyChomp").accessibilityAddTraits(.isButton)
    }
}
