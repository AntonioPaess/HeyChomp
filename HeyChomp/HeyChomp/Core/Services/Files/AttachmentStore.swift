import Foundation

/// Arquivos anexados às conversas e aos grupos, na pasta do app ("Baixar meus dados" e "Apagar
/// conta" já cobrem). Imagens entram reduzidas; documentos e áudios, só o texto; vídeo, os quadros e a fala.
struct AttachmentStore: Sendable {
    static let shared = AttachmentStore(directory: PersonalData.directory.appendingPathComponent("Attachments", isDirectory: true))
    /// Uma pergunta que continua o assunto ainda leva o arquivo mandado há pouco.
    static let reach = 4
    let directory: URL

    func url(_ item: ChatAttachment) -> URL { directory.appendingPathComponent(item.file) }

    /// A fala do vídeo, ao lado da folha de quadros.
    private func words(_ item: ChatAttachment) -> URL { url(item).appendingPathExtension("txt") }

    func save(_ document: CompanionDocument) throws -> ChatAttachment {
        let item = ChatAttachment(name: document.name, kind: document.kind, file: UUID().uuidString + (document.image != nil ? ".jpg" : ".txt"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try (document.image ?? Data(document.plainText.utf8)).write(to: url(item), options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(item).path)
        if document.kind == .video {
            try Data(document.plainText.utf8).write(to: words(item), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: words(item).path)
        }
        return item
    }

    /// Tudo ou nada: um anexo que não foi guardado não pode sumir calado do pedido.
    func save(_ documents: [CompanionDocument]) throws -> [ChatAttachment] {
        var saved: [ChatAttachment] = []
        do { for document in documents { saved.append(try save(document)) } } catch { remove(saved); throw error }
        return saved
    }

    func remove(_ items: [ChatAttachment]) { for item in items { try? FileManager.default.removeItem(at: url(item)); if item.kind == .video { try? FileManager.default.removeItem(at: words(item)) } } }

    func load(_ items: [ChatAttachment]) -> TurnAttachments {
        var result = TurnAttachments()
        for item in items {
            if item.kind == .image { result.images.append(TurnImage(path: url(item).path)); continue }
            if item.kind == .video {
                result.images.append(TurnImage(path: url(item).path))
                if let text = try? String(contentsOf: words(item), encoding: .utf8) { result.texts.append(.init(name: item.name + " (vídeo)", body: text)) }
                continue
            }
            let body = (try? String(contentsOf: url(item), encoding: .utf8)) ?? "(o arquivo não está mais neste Mac)"
            result.texts.append(.init(name: item.kind == .audio ? item.name + " (transcrição do áudio)" : item.name, body: body))
        }
        return result
    }

    /// Os anexos do último pedido; se ele não tem, os do mais recente que tinha.
    func recent(_ requests: [[ChatAttachment]]) -> TurnAttachments {
        load(requests.suffix(Self.reach).last { !$0.isEmpty } ?? [])
    }
}
