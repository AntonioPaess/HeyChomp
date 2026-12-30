import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Botão redondo do campo de mensagem.
private struct ComposerIcon: View {
    let symbol: String
    var open = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(CompanionStyle.ink)
            .frame(width: 30, height: 30).background(CompanionStyle.edge.opacity(open ? 0.16 : 0.07), in: Circle()).contentShape(Circle())
    }
}

/// O acesso de alguém que responde nesta conversa.
struct AccessSeat: Identifiable {
    enum Face { case team(LocalChatPersona), bot(BotLook) }
    let id: String
    let name: String
    let face: Face
    let level: AccessLevel
    let set: (AccessLevel) -> Void

    /// O mesmo acesso de Ajustes.
    @MainActor static func team(_ persona: LocalChatPersona) -> AccessSeat {
        AccessSeat(id: persona.rawValue, name: persona.title, face: .team(persona), level: EngineHost.shared.settings.accessLevels[persona.rawValue] ?? .askAlways) { level in
            var settings = EngineHost.shared.settings; settings.accessLevels[persona.rawValue] = level
            Task { await EngineHost.shared.update(settings) }
        }
    }
}

/// "+": arquivo, foto, vídeo, áudio ou uma pasta; e o acesso de quem responde.
struct AttachButton: View {
    let types: [UTType]
    let en: Bool
    let add: (URL) -> Void
    var seats: () -> [AccessSeat] = { [] }
    @ObservedObject private var panel = FilePanel.shared
    @State private var open = false
    var body: some View {
        Button { open.toggle(); if open { panel.warm() } } label: {
            ComposerIcon(symbol: "plus", open: open).opacity(panel.isOpening ? 0 : 1)
                .overlay { if panel.isOpening { ProgressView().controlSize(.small) } }
        }
        .buttonStyle(PressScale()).fixedSize()
        .help(en ? "Add" : "Adicionar").accessibilityLabel(en ? "Add" : "Adicionar")
        .popover(isPresented: $open, arrowEdge: .top) {
            AttachPanel(photos: types.contains(.image), en: en, seats: seats, files: { open = false; files() }, folder: { open = false; folder() })
        }
        .background { Button("") { open = false; files() }.keyboardShortcut("u").opacity(0).allowsHitTesting(false).accessibilityHidden(true) }
    }
    private func files() { FilePanel.show(FileAsk(many: true, types: types.map(\.identifier))) { $0.forEach(add) } }
    private func folder() { FilePanel.show(FileAsk(files: false, folders: true, many: true, prompt: en ? "Add" : "Adicionar")) { $0.forEach(add) } }
}

/// O painel do "+", com a mesma cara dos três pontos da conversa.
struct AttachPanel: View {
    let photos: Bool
    let en: Bool
    let seats: () -> [AccessSeat]
    let files: () -> Void
    let folder: () -> Void
    @State var page = Page.root
    @State private var hovered: String?
    /// Muda quando um acesso é trocado, para reler os níveis.
    @State private var turn = 0
    enum Page: Equatable { case root, people, person(String) }

    var body: some View {
        let _ = turn, all = seats()
        VStack(alignment: .leading, spacing: 2) {
            switch page {
            case .root:
                row("files", photos ? (en ? "Files or photos" : "Arquivos ou fotos") : (en ? "Document" : "Documento"), icon: "paperclip", action: files) { key("⌘U") }
                row("folder", en ? "Folder" : "Pasta", icon: "folder", action: folder) { EmptyView() }
                if !all.isEmpty {
                    line
                    row("access", en ? "Access" : "Acesso", icon: "hand.raised", action: { go(all.count == 1 ? .person(all[0].id) : .people) }) {
                        if all.count == 1 { note(all[0].level.name(en)) }
                        chevron
                    }
                }
            case .people:
                back(en ? "Access" : "Acesso", to: .root)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(all) { seat in
                            row(seat.id, seat.name, face: seat.face, action: { go(.person(seat.id)) }) { note(seat.level.name(en)); chevron }
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize).frame(height: CGFloat(min(7, all.count)) * 40)
            case .person(let id):
                if let seat = all.first(where: { $0.id == id }) {
                    back(seat.name, to: all.count == 1 ? .root : .people)
                    ForEach([AccessLevel.askAlways, .readAllowed, .allowed], id: \.self) { level in choice(level, seat) }
                }
            }
        }
        .padding(8).frame(width: 292).foregroundStyle(CompanionStyle.ink).background(CompanionStyle.surface)
    }

    private func go(_ next: Page) { hovered = nil; page = next }
    private var line: some View { Rectangle().fill(CompanionStyle.separator).frame(height: 1).padding(.vertical, 6) }
    private var chevron: some View { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(CompanionStyle.muted) }
    private func note(_ text: String) -> some View { Text(verbatim: text).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1) }
    private func key(_ text: String) -> some View { Text(verbatim: text).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 6).frame(height: 20).background(CompanionStyle.edge.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous)) }

    private func row<End: View>(_ id: String, _ title: String, icon: String? = nil, face: AccessSeat.Face? = nil, action: @escaping () -> Void, @ViewBuilder end: () -> End) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    switch face {
                    case .team(let persona): AgentRingAvatar(persona: persona, size: 24)
                    case .bot(let look): BotRingAvatar(look: look, size: 24)
                    case nil: if let icon { Image(systemName: icon).font(.system(size: 13)) }
                    }
                }.frame(width: 26)
                Text(verbatim: title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 8)
                end()
            }.padding(.horizontal, 10).frame(height: 38)
                .background(CompanionStyle.edge.opacity(hovered == id ? 0.10 : 0), in: SoftRect()).contentShape(SoftRect())
        }.buttonStyle(PressScale()).onHover { if $0 { hovered = id } else if hovered == id { hovered = nil } }
    }
    private func back(_ title: String, to page: Page) -> some View {
        row("back", title, icon: "chevron.left", action: { go(page) }) { EmptyView() }.accessibilityLabel(en ? "Back" : "Voltar")
    }
    private func choice(_ level: AccessLevel, _ seat: AccessSeat) -> some View {
        let on = seat.level == level, id = "level." + level.rawValue
        return Button { seat.set(level); turn += 1 } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(on ? CompanionStyle.accentInk : CompanionStyle.muted).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: level.name(en)).font(.system(size: 13))
                    Text(verbatim: level.meaning(en)).font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).padding(.vertical, 8)
                .background(CompanionStyle.edge.opacity(hovered == id ? 0.10 : 0), in: SoftRect()).contentShape(SoftRect())
        }.buttonStyle(PressScale()).onHover { if $0 { hovered = id } else if hovered == id { hovered = nil } }
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension AccessLevel {
    /// O que muda na prática, em uma linha.
    func meaning(_ en: Bool) -> String {
        switch self {
        case .askAlways: en ? "Asks before every action." : "Pergunta antes de cada ação."
        case .readAllowed: en ? "Reads on its own; asks to change anything." : "Lê sozinho; pergunta para mudar algo."
        case .allowed: en ? "Works on its own; asks to spend, send, delete or publish." : "Trabalha sozinho; pergunta para gastar, enviar, apagar ou publicar."
        }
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
                    if document.kind == .video { Text(en ? "frames and speech" : "quadros e fala").foregroundStyle(CompanionStyle.muted) }
                    if document.kind == .audio { Text(en ? "transcribed" : "transcrito").foregroundStyle(CompanionStyle.muted) }
                    Button { remove(index) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(CompanionStyle.muted).frame(width: 20, height: 20).contentShape(Rectangle()) }
                        .buttonStyle(PressScale()).disabled(disabled).accessibilityLabel(en ? "Remove \(document.name)" : "Remover \(document.name)")
                }.font(.system(size: 12)).padding(.leading, document.image == nil ? 10 : 4).padding(.trailing, 5).frame(height: 36)
                    .background(CompanionStyle.edge.opacity(0.08), in: SoftRect())
                    .help([.audio, .video].contains(document.kind) ? document.plainText : document.name)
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
        let images = items.filter { [.image, .video].contains($0.kind) }, files = items.filter { ![.image, .video].contains($0.kind) }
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
