import AppKit
import SwiftUI

/// O ícone da barra muda de forma, não só de cor: parado, trabalhando, pede você e ouvindo.
enum MenuBarIconState: Equatable, Sendable {
    case idle, working, asking(Int), listening
    init(_ snapshot: IslandSnapshot) {
        self = snapshot.listening ? .listening : !snapshot.approvals.isEmpty ? .asking(snapshot.approvals.count) : snapshot.works.isEmpty ? .idle : .working
    }
}

struct MenuBarIcon: View {
    @ObservedObject var notch: NotchWidgetViewModel
    let avatar: CompanionAvatar
    var body: some View {
        let state = MenuBarIconState(notch.snapshot)
        if let image = Self.image(avatar, state) { Image(nsImage: image).accessibilityLabel(label(state)) }
        else { Image(systemName: "face.smiling").accessibilityLabel("HeyChomp") }
    }
    private func label(_ state: MenuBarIconState) -> Text {
        switch state {
        case .idle: Text(verbatim: "HeyChomp")
        case .working: Text("HeyChomp, working")
        case .asking(let count): Text("HeyChomp, \(count) waiting for you")
        case .listening: Text("HeyChomp, listening")
        }
    }
    @MainActor static func image(_ avatar: CompanionAvatar, _ state: MenuBarIconState) -> NSImage? {
        guard let base = CompanionArtwork.menuBarImage(for: avatar) else { return nil }
        let mint = NSColor(CompanionStyle.accent)
        switch state {
        case .idle: return base
        case .listening:
            return NSImage(size: NSSize(width: 26, height: 22), flipped: false) { _ in
                mint.setFill()
                for (index, height) in [6.0, 12, 17, 10, 14, 6].enumerated() {
                    NSBezierPath(roundedRect: NSRect(x: 2.5 + Double(index) * 3.8, y: 11 - height / 2, width: 2, height: height), xRadius: 1, yRadius: 1).fill()
                }
                return true
            }
        case .working, .asking:
            return NSImage(size: NSSize(width: 28, height: 22), flipped: false) { _ in
                base.draw(in: NSRect(x: 0, y: 0, width: 22, height: 22))
                mint.setFill()
                guard case .asking(let count) = state else { NSBezierPath(ovalIn: NSRect(x: 21, y: 13, width: 6, height: 6)).fill(); return true }
                NSBezierPath(ovalIn: NSRect(x: 15, y: 9, width: 13, height: 13)).fill()
                let text = NSAttributedString(string: "\(min(count, 9))", attributes: [.font: NSFont.systemFont(ofSize: 9.5, weight: .bold), .foregroundColor: NSColor.black])
                let size = text.size()
                text.draw(at: NSPoint(x: 21.5 - size.width / 2, y: 15.5 - size.height / 2))
                return true
            }
        }
    }
}
