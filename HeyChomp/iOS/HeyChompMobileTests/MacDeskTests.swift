import Foundation
import Testing
@testable import HeyChompMobile

/// A resposta do Mac como ela chega ao iPhone, com um Mac de ensaio. Nada sai do aparelho.
@MainActor @Suite("Resposta do Mac sem conteúdo interno", .serialized) struct MacReplyTests {
    private nonisolated static let tool = #"{"tool": "read_file", "arguments": {"path": "a.swift", "options": {}}}"#
    private nonisolated static let swift = "```swift\nstruct Tom { var nome: String }\n\n\nlet lista = [\"a\": {}]\n```"
    private static var before: String { tr("Vou conferir o arquivo.", "I'll check the file.") }
    private static var after: String { tr("Pronto, o botão já salva.", "Done, the button saves now.") }
    private static var warning: String { AppLanguage.english ? "I couldn't answer this request. Ask again." : "Não consegui responder a este pedido. Peça de novo." }
    private static var plain: String { tr("arruma o botão de salvar", "fix the save button") }

    private func room() async -> (app: AppModel, mac: ReviewMac, folder: String) {
        let mac = ReviewMac(pace: 0.01), folder = "teste-\(UUID().uuidString)-", app = AppModel(folder: folder, store: mac)
        UserDefaults.standard.removeObject(forKey: "cloud.off")
        app.serveCloud(); app.serveDesk(); app.serveTalks()
        app.cloud.turnOn()
        await app.syncCloud()
        return (app, mac, folder)
    }
    private func leave(_ app: AppModel) throws { try app.eraseDevice(); UserDefaults.standard.removeObject(forKey: "cloud.off") }

    /// O que ficou na conversa, e o que volta do disco ao reabrir o app.
    private func receive(_ answer: String, to request: String) async throws -> (shown: String, saved: String) {
        let (app, mac, folder) = await room(), kind = Conversation.Kind.agent(.ada)
        mac.teamAnswer = answer
        app.askMac(request, in: kind)
        for _ in 0..<500 where !app.macWork.isEmpty { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        let shown = try #require(app.conversation(kind).messages.last), again = AppModel(folder: folder, store: ReviewMac(pace: 0.01))
        let saved = try #require(again.conversation(kind).messages.last)
        #expect(shown.speaker == .agent(.ada) && saved.id == shown.id && app.conversation(kind).messages.count == 2)
        try leave(app)
        return (shown.text, saved.text)
    }

    @Test("A prosa antes e depois do JSON interno fica, na tela e no que foi salvo", arguments: [
        tool, "```json\n\(tool)\n```", "```\n[\(tool)]\n```", "{\n  \"tool\": \"x\",\n  \"text\": \"use {nome} e ```\"\n}", #"{"tool": "x", "arguments": {"path": "a""#,
    ]) func keepsProse(inside: String) async throws {
        let reply = try await receive("\(Self.before)\n\n\(inside)\n\n\(Self.after)", to: Self.plain)
        #expect(reply.shown == "\(Self.before)\n\n\(Self.after)")
        #expect(reply.saved == reply.shown)
    }

    @Test("Só conteúdo interno vira o aviso, no idioma do app", arguments: [tool, "```json\n\(tool)\n```", "[\(tool), \(tool)]", "{tool: read_file}"]) func warns(answer: String) async throws {
        let reply = try await receive(answer, to: Self.plain)
        #expect(reply.shown == Self.warning && reply.saved == Self.warning)
    }

    @Test("JSON ou código pedido chega inteiro", arguments: [true, false]) func keepsRequested(mixed: Bool) async throws {
        let answer = mixed ? "\(Self.before)\n\n```json\n\(Self.tool)\n```\n\n\(Self.after)" : Self.tool
        let reply = try await receive(answer, to: tr("me manda isso em JSON", "send me that as JSON"))
        #expect(reply.shown == answer && reply.saved == answer)
    }

    @Test("Perguntar como configurar algo não é pedir código", arguments: [
        "Como configuro as notificações?", "How do I configure notifications?", "Onde ficam as configurações do app?", "Abre a config de som", "Is the configuration right?",
    ]) func configuringIsNotCode(request: String) async throws {
        let mixed = try await receive("\(Self.before)\n\n\(Self.tool)\n\n\(Self.after)", to: request)
        #expect(mixed.shown == "\(Self.before)\n\n\(Self.after)")
        #expect(mixed.saved == "\(Self.before)\n\n\(Self.after)")
        let alone = try await receive(Self.tool, to: request)
        #expect(alone.shown == Self.warning)
        #expect(alone.saved == Self.warning)
    }

    @Test("Arquivo de configuração e código pedidos chegam inteiros", arguments: [
        "Me manda o arquivo de configuração", "Show me the config", "Send me the configuration file", "O que tem no config.toml?", "Como configuro isso? Manda o JSON", "Write the code to configure notifications", "Escreve o código que configura as notificações",
    ]) func keepsRequestedConfig(request: String) async throws {
        let answer = "\(Self.before)\n\n\(Self.tool)\n\n\(Self.after)", reply = try await receive(answer, to: request)
        #expect(reply.shown == answer)
        #expect(reply.saved == answer)
    }

    @Test("Código e texto comum com chaves ou colchetes não mudam", arguments: [
        swift, "Use {nome} no lugar, veja a nota [1] e o item [opcional].", "O formato é {nome: valor}, e {} é vazio.", "Terminei.\nMudei `criar_lembrete` e `{\"tema\": \"escuro\"}`.",
        "O estilo a { color: red } saiu.", "- [ ] um\n- [x] dois", "| A | B |\n|---|---|\n| [1] | {x} |",
    ]) func keepsPlain(text: String) async throws {
        #expect(try await receive(text, to: Self.plain).shown == text)
        // Com um trecho interno no meio, só ele sai.
        let mixed = try await receive("\(text)\n\n\(Self.tool)\n\n\(Self.after)", to: Self.plain)
        #expect(mixed.shown == "\(text)\n\n\(Self.after)" && mixed.saved == mixed.shown)
    }

    @Test("A conversa sincronizada chegou antes: a mesma fala fica limpa, uma vez só, e o aviso do Mac não muda") func syncedFirst() async throws {
        let (app, mac, _) = await room(), dev = UUID(uuidString: ReviewMac.dev)!, kind = Conversation.Kind.bot(dev)
        app.askMac(Self.plain, in: kind)
        for _ in 0..<500 where app.macWork[kind]?.permits.isEmpty != false { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        let ask = try #require(app.macWork[kind]?.ask), id = UUID(), note = UUID(), raw = "\(Self.before)\n\n\(Self.tool)\n\n\(Self.after)", now = Date.now
        func put(_ name: String, _ value: some Encodable) async throws { _ = try await mac.save([name: CloudItem(body: JSONEncoder().encode(value), tag: Data())], removing: []) }
        try await put("line-" + id.uuidString, CloudLine(id: id.uuidString, talk: "bot/" + ReviewMac.dev, who: "bot/" + ReviewMac.dev, text: raw, date: now))
        await app.talks.sync()
        #expect(app.conversation(kind).messages.last?.text == raw)
        var reply = CloudReply(mac: "ensaio", name: "MacBook", state: .done)
        reply.lines = [.init(id: id.uuidString, bot: ReviewMac.dev, text: raw, date: now), .init(id: note.uuidString, bot: ReviewMac.dev, text: Self.tool, date: now, isNotice: true)]
        try await put("reply-" + ask.id, reply)
        for _ in 0..<500 where !app.macWork.isEmpty { await app.desk.round(); try? await Task.sleep(for: .milliseconds(10)) }
        await app.talks.sync()
        let messages = app.conversation(kind).messages
        #expect(messages.filter { $0.id == id }.map(\.text) == ["\(Self.before)\n\n\(Self.after)"])
        #expect(messages.first { $0.id == note }?.text == Self.tool)
        try leave(app)
    }
}
