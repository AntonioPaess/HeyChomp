import AppKit
import Foundation
import SwiftUI
import Testing

extension MacContractsTests {
    @Suite(.tags(.agentRoom, .isolated)) @MainActor struct AgentRoomStateTests {
        @Test("G17.01 — construir não conecta; conectar e draft por sessão são explícitos")
        func explicitConnectionAndDrafts() async {
            let fixture = IntegrationRoomFixture(); defer { fixture.cleanup() }
            let room = fixture.room
            #expect(fixture.backend.connects == 0 && room.sessions.isEmpty)
            await room.create(.codex, directory: "/private/tmp")
            #expect(room.notice?.contains("Connect Codex") == true)
            await room.connect(.codex)
            #expect(room.selectedID == fixture.a.id && room.messages.count == 1)
            room.draft = "draft a"; await room.select(fixture.b.id); room.draft = "draft b"
            await room.select(fixture.a.id); #expect(room.draft == "draft a")
        }
        @Test("G17.01 — histórico tardio não troca seleção nem apaga deltas cumulativos")
        func staleHistoryAndDeltas() async throws {
            let fixture = IntegrationRoomFixture(), gate = IntegrationGate(); defer { gate.release(); fixture.cleanup() }
            let room = fixture.room, backend = fixture.backend
            await room.connect(.codex); backend.readGate = gate
            let read = Task { await room.select(fixture.a.id) }
            defer { read.cancel() }
            do { try await IntegrationWait.until { gate.entered } }
            catch { gate.release(); await read.value; throw error }
            backend.onEvent?(.delta(sessionID: fixture.a.id, messageID: "stream", text: "Hello "))
            backend.onEvent?(.delta(sessionID: fixture.a.id, messageID: "stream", text: "Ada"))
            await room.select(fixture.b.id); gate.release(); await read.value
            #expect(room.selectedID == fixture.b.id && room.transcripts[fixture.a.id]?.last?.text == "Hello Ada" && room.loadingID == nil)
            backend.onEvent?(.message(sessionID: fixture.a.id, CodingMessage(id: "stream", role: .assistant, text: "Hello Ada!")))
            #expect(room.transcripts[fixture.a.id]?.filter { $0.id == "stream" }.count == 1)
        }
        @Test("G17.01 — deltas no mesmo batch preservam ordem e disconnect encerra loading")
        func orderedBatchAndDisconnect() async throws {
            let fixture = IntegrationRoomFixture(), gate = IntegrationGate(); defer { gate.release(); fixture.cleanup() }
            let room = fixture.room, backend = fixture.backend
            await room.connect(.codex)
            backend.onEvent?(.delta(sessionID: fixture.b.id, messageID: "first", text: "1"))
            backend.onEvent?(.delta(sessionID: fixture.b.id, messageID: "second", text: "2"))
            room.flushDeltas(); #expect(room.transcripts[fixture.b.id]?.suffix(2).map(\.id) == ["first", "second"])
            backend.readGate = gate
            let read = Task { await room.select(fixture.a.id) }; defer { read.cancel() }
            do { try await IntegrationWait.until { gate.entered } }
            catch { gate.release(); await read.value; throw error }
            room.disconnect(.codex); gate.release(); await read.value
            #expect(room.loadingID == nil)
        }
        @Test("G17.01 — envio confirmado deduplica usuário e requests respondem uma vez")
        func receiptAndApprovals() async {
            let fixture = IntegrationRoomFixture(); defer { fixture.cleanup() }
            let room = fixture.room, backend = fixture.backend, a = fixture.a
            await room.connect(.codex); room.draft = "ask"; await room.send()
            #expect(room.messages.last?.text == "ask")
            backend.onEvent?(.message(sessionID: a.id, CodingMessage(id: "provider-user", role: .user, text: "ask")))
            #expect(room.messages.filter { $0.text == "ask" }.count == 1 && room.messages.last?.id == "provider-user")
            #expect(room.selected?.state == .ready && backend.sent == ["ask"])
            var working = a; working.state = .working; working.managed = true; working.turnID = "t"
            backend.onEvent?(.session(working)); #expect(room.activeCount == 1 && !room.canSend)
            var waiting = working; waiting.state = .waiting; backend.onEvent?(.session(waiting))
            let request = CodingApproval(id: "approval", sessionID: a.id, title: "Question", detail: "", questions: [CodingQuestion(id: "q", title: "Choose", prompt: "Which folder?")])
            backend.onEvent?(.approval(request))
            await room.respond(request, allow: true, answers: [:]); #expect(backend.responses.isEmpty)
            await room.respond(request, allow: true, answers: ["q": "src"])
            #expect(room.requests.isEmpty && backend.responses == [request.id])
            await room.respond(request, allow: true, answers: ["q": "src"]); #expect(backend.responses.count == 1)
            var done = working; done.state = .completed; done.turnID = nil; backend.onEvent?(.session(done))
            #expect(room.activeCount == 0 && room.selected?.state == .completed)
            backend.onEvent?(.session(working)); backend.onEvent?(.approval(request)); room.disconnect(.codex)
            #expect(room.connected.isEmpty && room.selected?.state == .blocked && room.requests.isEmpty)
        }
        @Test("G17.01 — falha/retry remove envio rejeitado e preserva draft novo")
        func rejectionAndRetry() async throws {
            let fixture = IntegrationRoomFixture(), gate = IntegrationGate(); defer { gate.release(); fixture.cleanup() }
            let room = fixture.room, backend = fixture.backend
            await room.connect(.codex); backend.failSend = true; backend.sendGate = gate; room.draft = "rejected"
            let send = Task { await room.send() }; defer { send.cancel() }
            do { try await IntegrationWait.until { gate.entered } }
            catch { gate.release(); await send.value; throw error }
            #expect(room.draft.isEmpty && room.messages.last?.text == "rejected" && room.sending.contains(fixture.a.id))
            room.draft = "new words"; gate.release(); await send.value
            #expect(room.draft == "new words" && !room.messages.contains { $0.text == "rejected" })
            let failure = try #require(room.sendFailures[fixture.a.id])
            room.draft = "restore me"; await room.send()
            #expect(room.draft == "restore me" && room.sendFailures[fixture.a.id] != failure)
        }
    }
    @Suite(.tags(.agentRoom, .isolated)) @MainActor struct AgentRoomPresentationTests {
        @Test("G17.02 — sala/chat fixos, drafts sobrevivem hide/reveal e conclusão respeita página")
        func pinnedPresentation() async throws {
            let isolated = try TestDefaults(); defer { isolated.cleanup() }
            isolated.value.set(["Companion", "Audio", "AI agents", "Timers", "Clipboard", "Calendar", "Team", "System", "Keep awake", "Display & power"], forKey: "island.tools")
            let fixture = IntegrationRoomFixture(); defer { fixture.cleanup() }
            let room = fixture.room
            await room.connect(.codex); room.draft = "Retained draft"
            let surface = try PresentationFixture(defaultsFixture: isolated, agentRoom: room, createActivation: false)
            let preferences = surface.preferences, assistant = surface.assistant, notch = surface.notch
            defer { surface.cleanup() }
            notch.showAgentRoom(); #expect(notch.presentation == .agentRoom && notch.isVisible)
            notch.collapseAfterPointerExit(); #expect(notch.isVisible && notch.presentation == .agentRoom)
            notch.hide(); notch.showAgentRoom(); #expect(room.draft == "Retained draft")
            room.page = .chat; try await IntegrationWait.until { notch.geometry.bodyHeight == 404 }
            notch.collapseAfterPointerExit(); #expect(notch.isVisible && notch.presentation == .agentRoom)
            assistant.startFocusSession(minutes: 5); assistant.finishPomodoroFromWidget()
            try await IntegrationWait.until { notch.latestCompletion != nil }
            #expect(notch.isVisible && notch.presentation == .agentRoom && room.page == .chat)
            assistant.resetPomodoro()
            for _ in 0..<20 { await Task.yield() }
            #expect(notch.presentation == .agentRoom)
            notch.showTools(); notch.collapseAfterPointerExit(); #expect(!notch.isVisible)
            notch.showAgentRoom(); #expect(room.page == .room)
            #expect(!preferences.toolActions.contains(.avatars) && !IslandToolAction.allCases.contains(.avatars))
        }
        @Test("G17.02 — reconnect explícito ao enviar e limite de 16 KB")
        func reconnectAndLimit() async {
            let fixture = IntegrationRoomFixture(); defer { fixture.cleanup() }
            await fixture.room.connect(.codex); fixture.room.disconnect(.codex)
            let before = fixture.backend.connects
            fixture.room.draft = "reconnect and send"; await fixture.room.send()
            #expect(fixture.backend.connects == before + 1 && fixture.backend.sent.last == "reconnect and send")
            fixture.room.draft = String(repeating: "a", count: 16_385); await fixture.room.send()
            #expect(fixture.room.notice?.contains("16 KB") == true && !fixture.room.draft.isEmpty)
        }
    }
    @Suite(.tags(.agentRoom, .isolated)) @MainActor struct AgentSendAdmissionTests {
        @Test("G17.05 — externo enfileira sem autoria; waiting salvo não vira request próprio")
        func externalQueueAndWaitingMetadata() async {
            let backend = IntegrationRoomBackend()
            var external = CodingSession(provider: .codex, providerID: "external", title: "Desktop work", directory: "/private/tmp", state: .working, observed: true, externalOwner: true)
            backend.listed = [external]; backend.queueReceipts = true
            let room = AgentRoomViewModel(services: [.codex: backend]); defer { room.shutdown() }
            await room.connect(.codex); room.draft = "Follow up on desktop work"
            #expect(room.canSend); await room.send(to: external.id)
            #expect(backend.sent == ["Follow up on desktop work"] && room.draft.isEmpty)
            #expect(room.messages.last?.id == "queued:1" && room.selected?.state == .working && room.selected?.managed == false)
            #expect(!room.sending.contains(external.id) && room.notice?.contains("Queued in Codex") == true)
            backend.onEvent?(.message(sessionID: external.id, CodingMessage(id: "queued:1", role: .user, text: "Follow up on desktop work")))
            #expect(room.messages.filter { $0.text == "Follow up on desktop work" }.count == 1)
            external.state = .waiting; backend.onEvent?(.session(external)); room.draft = "Resume through the owner"
            #expect(room.canSend); await room.send(); #expect(backend.sent.count == 2)
        }
        @Test("G17.05 — request próprio bloqueia; callback antigo não usa draft da nova seleção")
        func ownedRequestAndStaleSelection() async {
            let backend = IntegrationRoomBackend()
            let external = CodingSession(provider: .codex, providerID: "external", title: "Attached", directory: "/private/tmp", state: .working, turnID: "owned-turn", managed: true)
            let other = CodingSession(provider: .codex, providerID: "other", title: "Other", directory: "/private/tmp")
            backend.listed = [external, other]
            let room = AgentRoomViewModel(services: [.codex: backend]); defer { room.shutdown() }
            await room.connect(.codex); room.draft = "Steer the attached turn"
            #expect(room.canSend); await room.send(); #expect(backend.sent.count == 1)
            backend.onEvent?(.approval(CodingApproval(id: "owned-approval", sessionID: external.id, title: "Allow?", detail: "")))
            room.draft = "Keep this draft"; #expect(!room.canSend); await room.send()
            #expect(backend.sent.count == 1 && room.draft == "Keep this draft" && room.notice?.contains("pending request") == true)
            await room.select(other.id); room.draft = "Another chat's draft"; await room.send(to: external.id)
            #expect(backend.sent.count == 1 && room.draft == "Another chat's draft" && room.drafts[external.id] == "Keep this draft")
        }
        @Test("G17.05 — Claude trabalhando bloqueia queries sobrepostas")
        func claudeAlreadyWorking() async {
            let backend = IntegrationRoomBackend(.claude)
            backend.listed = [CodingSession(provider: .claude, providerID: "running", title: "Running", directory: "/private/tmp", state: .working, managed: true)]
            let room = AgentRoomViewModel(services: [.claude: backend]); defer { room.shutdown() }
            await room.connect(.claude); room.draft = "Do not start overlapping queries"
            #expect(!room.canSend); await room.send()
            #expect(backend.sent.isEmpty && !room.draft.isEmpty && room.notice?.contains("still working") == true)
        }
    }
    @Suite(.tags(.agentRoom, .nativeView)) @MainActor struct AgentComposerTests {
        @Test("G17.04 — native composer keeps its draft, localized label and contrast through presentation changes")
        func presentationRefresh() async throws {
            var draft = "Visible draft", sends = 0
            let binding = Binding(get: { draft }, set: { draft = $0 })
            let host = NSHostingView(rootView: AgentChatComposer(text: binding, placeholder: "Pergunte ao Chomp…", submit: { sends += 1 }))
            let panel = NSPanel(contentRect: NSRect(x: -5000, y: -5000, width: 360, height: 44), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false; panel.contentView = host
            defer { panel.contentView = nil; panel.close() }
            host.frame = NSRect(x: 0, y: 0, width: 360, height: 44); host.layoutSubtreeIfNeeded()
            func editor(in view: NSView) -> AgentChatEditor? {
                if let field = view as? AgentChatEditor { return field }
                return view.subviews.lazy.compactMap { editor(in: $0) }.first
            }
            try await IntegrationWait.until { editor(in: host)?.accessibilityLabel() == "Pergunte ao Chomp…" }
            let field = try #require(editor(in: host))
            #expect(field.placeholderString == "Pergunte ao Chomp…" && field.stringValue == draft)
            host.rootView = AgentChatComposer(text: binding, placeholder: "Ask Ada…", submit: { sends += 1 })
            try await IntegrationWait.until { field.accessibilityLabel() == "Ask Ada…" }
            #expect(field.placeholderString == "Ask Ada…" && field.stringValue == "Visible draft" && sends == 0)
            for (name, lightText) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
                let appearance = try #require(NSAppearance(named: name)); field.appearance = appearance
                var resolved: NSColor?
                appearance.performAsCurrentDrawingAppearance { resolved = field.textColor?.usingColorSpace(.sRGB) }
                let color = try #require(resolved)
                let luminance = color.redComponent * 0.2126 + color.greenComponent * 0.7152 + color.blueComponent * 0.0722
                #expect(lightText ? luminance > 0.6 : luminance < 0.4)
            }
        }

        @Test("G17.30 — Shift+Enter quebra a linha no cursor e não envia; Enter envia")
        func lineBreak() throws {
            let editor = AgentChatEditor(frame: NSRect(x: 0, y: 0, width: 300, height: 40)); var draft = "", sends = 0, shift = true
            let panel = NSPanel(contentRect: NSRect(x: -5000, y: -5000, width: 300, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false; panel.contentView?.addSubview(editor)
            defer { panel.close() }
            editor.changed = { draft = $0 }; editor.submit = { sends += 1 }; editor.shiftDown = { shift }
            editor.stringValue = "umdois"
            #expect(panel.makeFirstResponder(editor))
            let text = try #require(editor.currentEditor() as? NSTextView)
            text.setSelectedRange(NSRange(location: 2, length: 0))
            #expect(editor.control(editor, textView: text, doCommandBy: #selector(NSResponder.insertNewline(_:))))
            #expect(text.string == "um\ndois" && draft == "um\ndois" && sends == 0)
            #expect(editor.height(for: 300, text: draft) > editor.height(for: 300, text: "um"))
            shift = false
            #expect(editor.control(editor, textView: text, doCommandBy: #selector(NSResponder.insertNewline(_:))))
            #expect(sends == 1 && draft == "um\ndois")
        }

        @Test("G17.04 — texto alterado atualiza draft e envia uma vez, novo contexto limpa")
        func composer() {
            let editor = AgentChatEditor(); var draft = "", sends = 0
            editor.changed = { draft = $0 }; editor.submit = { sends += 1 }
            editor.update(text: "", focusID: "owned"); editor.stringValue = "Typing without committing"
            editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            #expect(draft == "Typing without committing")
            editor.sendDraft(); #expect(sends == 1 && draft == editor.stringValue)
            editor.update(text: "", focusID: "other"); #expect(editor.stringValue.isEmpty)
        }
        @Test("G17.04 — field editor offscreen preserva texto ainda não notificado")
        func uncommittedNativeText() throws {
            let editor = AgentChatEditor(); var draft = "", sends = 0
            editor.changed = { draft = $0 }; editor.submit = { sends += 1 }; editor.update(text: "", focusID: "owned")
            let panel = NSPanel(contentRect: NSRect(x: -5000, y: -5000, width: 300, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.makeFirstResponder(nil); panel.contentView = nil; panel.close() }
            editor.frame = NSRect(x: 0, y: 0, width: 300, height: 28); panel.contentView = editor
            try #require(panel.makeFirstResponder(editor)); editor.selectText(nil)
            let native = try #require(editor.currentEditor() as? NSTextView)
            native.string = "Uncommitted native text"; editor.update(text: "", focusID: "owned")
            #expect(native.string == "Uncommitted native text")
            editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            #expect(draft == "Uncommitted native text")
            editor.sendDraft(); #expect(sends == 1 && draft == "Uncommitted native text")
        }

        private final class ScrollSpyView: NSView {
            var events = 0
            override func scrollWheel(with event: NSEvent) { events += 1 }
        }

        private func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }

        private func editor(in view: NSView) -> AgentChatEditor? {
            if let field = view as? AgentChatEditor { return field }
            return view.subviews.lazy.compactMap { editor(in: $0) }.first
        }

        private func wheelEvent(deltaY: Int32) throws -> NSEvent {
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: deltaY, wheel2: 0, wheel3: 0))
            return try #require(NSEvent(cgEvent: cg))
        }

        private func hostedComposer(
            text: Binding<String>,
            focusID: String? = nil,
            placeholder: String = "Pergunte ao Chomp…",
            pilot: ComposerPilot? = nil,
            maxHeight: CGFloat,
            submit: @escaping () -> Void
        ) -> AnyView {
            let base = AgentChatComposer(text: text, focusID: focusID, placeholder: placeholder, pilot: pilot, submit: submit)
            if maxHeight <= 52 {
                return AnyView(
                    VStack(spacing: 0) {
                        base.frame(minHeight: 20, maxHeight: maxHeight).fixedSize(horizontal: false, vertical: true).frame(width: 300)
                        Spacer(minLength: 0)
                    }.frame(width: 320, height: 240, alignment: .top)
                )
            }
            return AnyView(
                VStack(spacing: 0) {
                    base.frame(width: 300)
                    Spacer(minLength: 0)
                }.frame(width: 320, height: 240, alignment: .top)
            )
        }

        @Test("G37.08 — texto longo rola com mouse e barra visível nos limites de 160 e 52 pontos", arguments: [CGFloat(160), CGFloat(52)])
        func longTextScrollsAtLimits(maxHeight: CGFloat) async throws {
            var draft = (1...28).map { "Linha \($0) de uma mensagem comprida para testar a rolagem da caixa." }.joined(separator: "\n")
            var sends = 0
            let binding = Binding(get: { draft }, set: { draft = $0 })
            let host = NSHostingView(rootView: hostedComposer(text: binding, maxHeight: maxHeight, submit: { sends += 1 }))
            let panel = NSPanel(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 240), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false; panel.contentView = host
            defer { panel.makeFirstResponder(nil); panel.contentView = nil; panel.close() }
            host.frame = NSRect(x: 0, y: 0, width: 320, height: 240); host.layoutSubtreeIfNeeded()
            try await IntegrationWait.until { self.editor(in: host) != nil }
            host.layoutSubtreeIfNeeded()

            let scroll = try #require(scrollView(in: host), "Caixa de mensagem precisa de NSScrollView para rolar texto longo")
            scroll.layoutSubtreeIfNeeded()
            #expect(scroll.bounds.height <= maxHeight + 1 && scroll.bounds.height >= maxHeight - 12)
            #expect(scroll.hasVerticalScroller)

            let document = try #require(scroll.documentView)
            let visibleHeight = scroll.contentView.bounds.height
            #expect(document.frame.height > visibleHeight + 10)

            // A janela precisa assentar: antes disso, até a área de rolagem padrão ignora a roda.
            try await Task.sleep(for: .milliseconds(50))
            let topY: CGFloat = document.isFlipped ? 0 : max(0, document.frame.height - visibleHeight)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: topY))
            scroll.reflectScrolledClipView(scroll.contentView)
            let atTop = scroll.contentView.bounds.origin.y

            scroll.scrollWheel(with: try wheelEvent(deltaY: -80))
            let afterDown = scroll.contentView.bounds.origin.y
            #expect(document.isFlipped ? afterDown > atTop + 1 : afterDown < atTop - 1)

            scroll.scrollWheel(with: try wheelEvent(deltaY: 80))
            let afterUp = scroll.contentView.bounds.origin.y
            #expect(document.isFlipped ? afterUp < afterDown - 1 : afterUp > afterDown + 1)
            #expect(sends == 0)
        }

        @Test("G37.09 — texto curto mantém altura compacta e não prende a rolagem da conversa", arguments: [CGFloat(160), CGFloat(52)])
        func shortTextKeepsHeightAndPassesScroll(maxHeight: CGFloat) async throws {
            var draft = "oi"
            let binding = Binding(get: { draft }, set: { draft = $0 })
            let host = NSHostingView(rootView: hostedComposer(text: binding, maxHeight: maxHeight, submit: {}))
            let spy = ScrollSpyView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
            host.frame = spy.bounds; spy.addSubview(host)
            let panel = NSPanel(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 240), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false; panel.contentView = spy
            defer { panel.makeFirstResponder(nil); panel.contentView = nil; panel.close() }
            spy.layoutSubtreeIfNeeded(); host.layoutSubtreeIfNeeded()
            try await IntegrationWait.until { self.editor(in: host) != nil }
            host.layoutSubtreeIfNeeded()

            let field = try #require(editor(in: host))
            let scroll = scrollView(in: host)
            let height = scroll?.bounds.height ?? field.bounds.height
            #expect(height > 0 && height <= 30)
            if let scroll, let document = scroll.documentView {
                #expect(document.frame.height <= scroll.contentView.bounds.height + 2)
            }

            let target: NSView = scroll ?? field
            target.scrollWheel(with: try wheelEvent(deltaY: -60))
            #expect(spy.events > 0)
        }

        @Test("G37.10 — caixa hospedada preserva Enter, Shift+Enter, menção via ComposerPilot e atualização do ditado")
        func editingPreservedInHostedComposer() async throws {
            var draft = "oi @ri", sends = 0, shift = true
            let pilot = ComposerPilot()
            let binding = Binding(get: { draft }, set: { draft = $0 })
            let host = NSHostingView(rootView: hostedComposer(text: binding, focusID: "edit", pilot: pilot, maxHeight: 160, submit: { sends += 1 }))
            let panel = NSPanel(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 240), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false; panel.contentView = host
            defer { panel.makeFirstResponder(nil); panel.contentView = nil; panel.close() }
            host.frame = NSRect(x: 0, y: 0, width: 320, height: 240); host.layoutSubtreeIfNeeded()
            try await IntegrationWait.until { self.editor(in: host) != nil }
            let field = try #require(editor(in: host))
            field.shiftDown = { shift }

            #expect(panel.makeFirstResponder(field))
            pilot.replace(NSRange(location: 3, length: 3), with: "@Rita ")
            #expect(draft == "oi @Rita ")

            let text = try #require(field.currentEditor() as? NSTextView)
            text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
            #expect(field.control(field, textView: text, doCommandBy: #selector(NSResponder.insertNewline(_:))))
            #expect(draft == "oi @Rita \n" && sends == 0)

            let dictated = draft + (1...12).map { "trecho ditado \($0)" }.joined(separator: " ")
            draft = dictated
            host.rootView = hostedComposer(text: binding, focusID: "edit", pilot: pilot, maxHeight: 160, submit: { sends += 1 })
            host.layoutSubtreeIfNeeded()
            try await IntegrationWait.until { field.stringValue == dictated }
            #expect(field.stringValue == dictated)

            shift = false
            #expect(panel.makeFirstResponder(field))
            let afterDictation = try #require(field.currentEditor() as? NSTextView)
            #expect(field.control(field, textView: afterDictation, doCommandBy: #selector(NSResponder.insertNewline(_:))))
            #expect(sends == 1 && draft == dictated)
        }
    }
}
