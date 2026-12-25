import AVFoundation
import Foundation
import Speech
import Testing

@MainActor private final class FakeCapture: VoiceCapturing {
    var receive: (@MainActor (VoiceCaptureEvent) -> Void)?
    var finished = 0, cancelled = 0
    var denied = false
    func prepareAccess() async throws { if denied { throw VoiceCaptureFailure.microphoneAccess } }
    func start(language: String, receive: @escaping @MainActor (VoiceCaptureEvent) -> Void) throws { self.receive = receive }
    func finish() { finished += 1 }
    func cancel() { cancelled += 1 }
}

@MainActor private final class FailingHost: EngineChatHosting {
    func turn(_ text: String, agent: AgentRef, transcript: [TranscriptEntry], instructions: String, conversationID: String?, userChoice: ModelRef?) async -> AsyncStream<EngineEvent> {
        AsyncStream { $0.yield(.failed("motivo")); $0.finish() }
    }
    func respond(_ key: String, allow: Bool, always: Bool) async {}
}

extension LogicTests {
    @Suite(.timeLimit(.minutes(1)))
    @MainActor struct ConversationToolsTests {
        private final class Draft { var text = ""; var failure: String? }

        private func dictate(_ capture: FakeCapture, _ draft: Draft) async -> DictationController {
            let dictation = DictationController(makeCapture: { capture })
            dictation.toggle("a", language: "pt-BR", read: { draft.text }, write: { draft.text = $0 }, fail: { draft.failure = $0 })
            for _ in 0..<200 where dictation.phase == .preparing { try? await Task.sleep(for: .milliseconds(5)) }
            return dictation
        }

        @Test("G37.01 o ditado completa o rascunho, corrige as parciais e espera as últimas palavras")
        func dictation() async {
            let capture = FakeCapture(), draft = Draft()
            draft.text = "Oi,"
            let dictation = await dictate(capture, draft)
            capture.receive?(.recognition(text: "anota", final: false))
            capture.receive?(.recognition(text: "anota aí", final: false))
            #expect(draft.text == "Oi, anota aí" && dictation.isActive("a"))
            dictation.finish()
            #expect(capture.finished == 1 && dictation.phase == .finishing)
            capture.receive?(.recognition(text: "anota aí, amanhã", final: true))
            #expect(draft.text == "Oi, anota aí, amanhã" && dictation.phase == .idle)
        }

        @Test("G37.02 editar ou enviar no meio solta o microfone e não reescreve o texto")
        func editingWins() async {
            let capture = FakeCapture(), draft = Draft()
            let dictation = await dictate(capture, draft)
            capture.receive?(.recognition(text: "um", final: false))
            draft.text = ""
            capture.receive?(.recognition(text: "um dois", final: false))
            #expect(draft.text.isEmpty && dictation.phase == .idle && capture.cancelled == 1)
        }

        @Test("G37.03 sem permissão ou com a voz em uso, o ditado explica e não ouve")
        func refusals() async {
            let capture = FakeCapture(), draft = Draft()
            capture.denied = true
            let dictation = await dictate(capture, draft)
            #expect(dictation.phase == .idle && draft.failure != nil && capture.receive == nil)

            let busy = DictationController(makeCapture: { FakeCapture() })
            busy.voiceBusy = { true }
            draft.failure = nil
            busy.toggle("a", language: "pt-BR", read: { "" }, write: { _ in }, fail: { draft.failure = $0 })
            #expect(busy.phase == .idle && draft.failure != nil)
        }

        @Test("G37.04 o áudio chega ao reconhecimento no formato que ele exige")
        func audioFormat() async throws {
            guard #available(macOS 26.0, *) else { return }
            let natural = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
            let target = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
            let feed = SpeechAnalyzerAudioFeed(continuation: continuation, inputFormat: natural, targetFormat: target) { _ in }
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: natural, frameCapacity: 4_800))
            buffer.frameLength = 4_800
            feed.append(buffer); feed.finish()
            var formats: [AVAudioFormat] = []
            for await input in stream { formats.append(input.buffer.format) }
            #expect(formats == [target])
        }

        @Test("G37.05 passa de 20 conversas, grava, e apaga várias de uma vez")
        func manyConversations() async throws {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("history.json")
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let chat = LocalChatViewModel(generator: UnavailableLocalChatEngine(), store: JSONLocalChatStore(url: url))
            for _ in 0..<25 { _ = await chat.create() }
            #expect(chat.conversations.count == 25 && chat.notice == nil)
            let kept = Set(chat.conversations.suffix(3).map(\.id))
            await chat.delete(Set(chat.conversations.map(\.id)).subtracting(kept))
            #expect(Set(chat.conversations.map(\.id)) == kept)
            #expect(chat.selectedID.map(kept.contains) == true)
            #expect(Set(try await JSONLocalChatStore(url: url).load().map(\.id)) == kept)
        }

        @Test("G37.07 se a resposta falha, o texto enviado volta para a caixa")
        func failedTextReturns() async throws {
            let host = FailingHost()
            let chat = LocalChatViewModel(generator: EngineChatGenerator(host: host, center: EnginePermissionCenter(), instructions: { _ in "" }))
            let id = try #require(await chat.create())
            let editor = AgentChatEditor()
            chat.drafts[id] = "teste"; editor.update(text: "teste", focusID: id)
            chat.send(to: id); editor.update(text: chat.drafts[id] ?? "", focusID: id)
            #expect(editor.stringValue.isEmpty)
            for _ in 0..<400 where chat.generatingID != nil { try? await Task.sleep(for: .milliseconds(5)) }
            editor.update(text: chat.drafts[id] ?? "", focusID: id)
            #expect(editor.stringValue == "teste" && chat.notice == "motivo")
        }

        @Test("G37.06 a caixa de texto cresce com o ditado até o limite")
        func composerGrows() {
            let editor = AgentChatEditor()
            let one = editor.height(for: 300, text: "oi"), long = String(repeating: "uma frase ditada bem comprida ", count: 6)
            #expect(editor.height(for: 300, text: long) > one * 2)
            #expect(editor.height(for: 300, text: String(repeating: long, count: 20)) == AgentChatEditor.heights.upperBound)
        }
    }
}
