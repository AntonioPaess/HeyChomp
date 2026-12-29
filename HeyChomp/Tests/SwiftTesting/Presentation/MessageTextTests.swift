import AppKit
import SwiftUI
import Testing

private final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true }; override var isKeyWindow: Bool { true } }
@MainActor private final class SilentAI: LocalChatGenerating {
    var readiness: LocalChatReadiness { .available }
    func generate(history: [LocalChatMessage], persona: LocalChatPersona, onSnapshot: @escaping @MainActor (String) -> Void) async throws -> String { "" }
}

extension LogicTests {
    @Suite("Texto das mensagens") @MainActor struct MessageTextTests {
        private func view(in root: NSView) -> SelectableTextView? {
            (root as? SelectableTextView) ?? root.subviews.lazy.compactMap { view(in: $0) }.first
        }

        @Test func oMouseSelecionaDeUmParagrafoAoOutro() async throws {
            let window = KeyWindow(contentRect: NSRect(x: -6000, y: 0, width: 500, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: AgentMarkdownView(markdown: "Primeira linha com **negrito**.\n\n- Um item\n- Outro item").frame(width: 500, height: 200, alignment: .topLeading))
            window.contentView = host; window.orderFrontRegardless(); defer { window.close() }
            try await Task.sleep(for: .milliseconds(300))
            let text = try #require(view(in: host))
            #expect(text.string == "Primeira linha com negrito.\n•\tUm item\n•\tOutro item")
            let box = text.convert(text.bounds, to: nil)
            func event(_ kind: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            }
            let start = NSPoint(x: box.minX + 1, y: box.maxY - 6), end = NSPoint(x: box.minX + 300, y: box.minY + 4)
            NSApp.postEvent(try event(.leftMouseDragged, end), atStart: false); NSApp.postEvent(try event(.leftMouseUp, end), atStart: false)
            window.sendEvent(try event(.leftMouseDown, start))
            for _ in 0..<4 { if let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .now.addingTimeInterval(0.05), inMode: .default, dequeue: true) { window.sendEvent(next) } }
            let picked = (text.string as NSString).substring(with: text.selectedRange())
            #expect(picked.contains("linha com negrito.\n•\tUm item\n•\tOutro"), "\(picked) \(box)")
            // A cor do tema não vai junto na cópia.
            #expect(text.writablePasteboardTypes == [.string])
        }

        @Test func continuarEmOutraConversaNaoMexeNaOriginal() async throws {
            var health = LocalChatMessage(role: .assistant, text: "Você dormiu bem."); health.stays = true
            let talk = LocalChatConversation(persona: .rita, title: "Sono", messages: [.init(role: .user, text: "Como dormi?"), health, .init(role: .user, text: "E ontem?"), .init(role: .assistant, text: "Pior.")])
            let chat = LocalChatViewModel(generator: SilentAI(), store: MemoryLocalChatStore([talk])); await chat.prepare()
            let id = try #require(await chat.fork(talk.id, at: health.id)), made = try #require(chat.conversations.first { $0.id == id })
            #expect(made.messages.map(\.text) == ["Como dormi?", "Você dormiu bem."])
            #expect(made.messages[1].stays == true && made.persona == .rita && chat.selectedID == id)
            #expect(Set(made.messages.map(\.id)).isDisjoint(with: talk.messages.map(\.id)))
            #expect(chat.conversations.first { $0.id == talk.id }?.messages == talk.messages)
            #expect(await chat.fork(talk.id, at: "não existe") == nil)
        }
    }
}
