import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Botão redondo do campo de mensagem.
private struct ComposerIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink)
            .frame(width: 30, height: 30).background(CompanionStyle.edge.opacity(0.07), in: Circle()).contentShape(Circle())
    }
}

/// "+": imagem, áudio ou documento.
struct AttachButton: View {
    let types: [UTType]
    let en: Bool
    let add: (URL) -> Void
    var body: some View {
        let title = types.contains(.image) ? (en ? "Attach image, audio or document" : "Anexar imagem, áudio ou documento") : (en ? "Attach document" : "Anexar documento")
        Button {
            let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
            panel.allowedContentTypes = types
            if panel.runModal() == .OK { panel.urls.forEach(add) }
        } label: { ComposerIcon(symbol: "plus") }.buttonStyle(PressScale()).help(title).accessibilityLabel(title)
    }
}

/// Fala vira texto no campo, neste Mac. Quem manda é a pessoa.
struct DictationButton: View {
    @ObservedObject private var dictation = DictationController.shared
    /// Na chamada, o microfone já está em uso.
    @ObservedObject private var call = LiveCall.shared
    let id: String
    let en: Bool
    var disabled = false
    let read: () -> String
    let write: (String) -> Void
    let fail: (String) -> Void
    @Environment(\.islandReduceMotion) private var reduceMotion
    var body: some View {
        let on = dictation.isActive(id)
        let title = !on ? (en ? "Dictate" : "Ditar") : dictation.phase == .listening ? (en ? "Listening. Click to stop." : "Ouvindo. Clique para parar.") : (en ? "One moment…" : "Um momento…")
        Button {
            dictation.toggle(id, language: SpatialAssistantCoordinator.activeInstance?.responseLanguage ?? "pt-BR", read: read, write: write, fail: fail)
        } label: {
            Image(systemName: on ? "waveform" : "mic").font(.system(size: 13, weight: .semibold))
                .symbolEffect(.variableColor.iterative, isActive: dictation.phase == .listening && on && !reduceMotion)
                .foregroundStyle(on ? CompanionStyle.accentOnFill : CompanionStyle.ink)
                .frame(width: 30, height: 30)
                .background(on ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.07), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(PressScale()).disabled(disabled || call.isOn || dictation.phase == .finishing).help(title).accessibilityLabel(title)
        .onDisappear { if dictation.isActive(id) { dictation.cancel() } }
        .onChange(of: disabled || call.isOn) { _, now in if now, dictation.isActive(id) { dictation.cancel() } }
        .onChange(of: id) { old, _ in if dictation.isActive(old) { dictation.cancel() } }
    }
}

/// O que vai junto com a próxima mensagem.
struct AttachmentStrip: View {
    let documents: [CompanionDocument]
    /// Arquivos ainda sendo lidos ou transcritos.
    let loading: Int
    let en: Bool
    var disabled = false
    let remove: (Int) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(documents.enumerated()), id: \.offset) { index, document in
                HStack(spacing: 7) {
                    if let data = document.image, let image = NSImage(data: data) { AttachmentThumb(image: image, side: 28) }
                    else { Image(systemName: document.kind == .audio ? "waveform" : "doc.text").foregroundStyle(CompanionStyle.accentInk) }
                    Text(verbatim: document.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170)
                    if document.kind == .audio { Text(en ? "transcribed" : "transcrito").foregroundStyle(CompanionStyle.muted) }
                    Button { remove(index) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(CompanionStyle.muted).frame(width: 20, height: 20).contentShape(Rectangle()) }
                        .buttonStyle(PressScale()).disabled(disabled).accessibilityLabel(en ? "Remove \(document.name)" : "Remover \(document.name)")
                }.font(.system(size: 12)).padding(.leading, document.image == nil ? 10 : 4).padding(.trailing, 5).frame(height: 36)
                    .background(CompanionStyle.edge.opacity(0.08), in: SoftRect())
                    .help(document.kind == .audio ? document.plainText : document.name)
            }
            if loading > 0 {
                HStack(spacing: 7) { ProgressView().controlSize(.small); Text(en ? "Reading…" : "Lendo o arquivo…").foregroundStyle(CompanionStyle.muted) }
                    .font(.system(size: 12)).padding(.horizontal, 10).frame(height: 36).background(CompanionStyle.edge.opacity(0.08), in: SoftRect())
            }
        }.fixedSize(horizontal: true, vertical: false)
    }
}

/// Os arquivos de uma mensagem já enviada. Clicar abre o que foi guardado (do áudio, a transcrição).
struct MessageAttachments: View {
    let items: [ChatAttachment]
    var store = AttachmentStore.shared
    var body: some View {
        let images = items.filter { $0.kind == .image }, files = items.filter { $0.kind != .image }
        VStack(alignment: .trailing, spacing: 6) {
            if !images.isEmpty { HStack(spacing: 6) { ForEach(images, id: \.file) { item in
                Button { NSWorkspace.shared.open(store.url(item)) } label: {
                    if let image = NSImage(contentsOf: store.url(item)) { AttachmentThumb(image: image, side: images.count == 1 ? 180 : 96) } else { chip(item) }
                }.buttonStyle(PressScale()).help(item.name).accessibilityLabel(item.name)
            } } }
            ForEach(files, id: \.file) { item in
                Button { NSWorkspace.shared.open(store.url(item)) } label: { chip(item) }.buttonStyle(PressScale()).help(item.name).accessibilityLabel(item.name)
            }
        }
    }
    private func chip(_ item: ChatAttachment) -> some View {
        HStack(spacing: 7) {
            Image(systemName: item.symbol).foregroundStyle(CompanionStyle.accentInk)
            Text(verbatim: item.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
        }.fixedSize(horizontal: true, vertical: false).font(.system(size: 12)).padding(.horizontal, 10).frame(height: 32).background(CompanionStyle.edge.opacity(0.08), in: SoftRect()).contentShape(SoftRect())
    }
}

struct AttachmentThumb: View {
    let image: NSImage
    let side: CGFloat
    var body: some View {
        Image(nsImage: image).resizable().scaledToFill().frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side > 40 ? 14 : 8, style: .continuous)).contentShape(Rectangle())
    }
}

/// O que veio da área de transferência: arquivos do Finder ou uma captura.
enum PastedAttachment {
    case file(URL), image(Data)
    static func read(_ board: NSPasteboard) -> [Self] {
        let files = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty { return files.map(Self.file) }
        // Texto copiado de um app às vezes leva uma imagem junto: vale o texto.
        guard board.string(forType: .string) == nil, let data = board.data(forType: .png) ?? board.data(forType: .tiff) else { return [] }
        return [.image(data)]
    }
    func load(_ language: String) async throws -> CompanionDocument {
        switch self {
        case .file(let url): return try await CompanionDocument.load(url, language: language)
        case .image(let data): return try await Task.detached(priority: .userInitiated) { try CompanionDocument.image(data, name: "Imagem colada.jpg") }.value
        }
    }
}
