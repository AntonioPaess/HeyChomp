import AVKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Imagem ou vídeo que um bot criou e citou na resposta. Só vale o que está na pasta do projeto e existe.
struct ReplyMedia: Equatable, Identifiable, Sendable {
    let url: URL
    let isVideo: Bool
    var id: String { url.path }

    static func find(_ text: String, in folder: String) -> [ReplyMedia] {
        let home = URL(fileURLWithPath: folder, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        // Entre crases ou parênteses o caminho pode ter espaço; solto no texto, não.
        let pattern = #"`([^`\n]+\.[A-Za-z0-9]{2,5})`|\]\(<?([^)>\n]+\.[A-Za-z0-9]{2,5})>?\)|([^\s`()<>\[\]"']+\.[A-Za-z0-9]{2,5})"#
        guard let words = try? NSRegularExpression(pattern: pattern) else { return [] }
        var found: [ReplyMedia] = []
        for match in words.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = (1...3).lazy.compactMap({ Range(match.range(at: $0), in: text) }).first else { continue }
            var path = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "*_,;:"))
            if path.hasPrefix("file://") { path = URL(string: path)?.path ?? path }
            guard !path.contains("://"), let type = UTType(filenameExtension: (path as NSString).pathExtension), type.conforms(to: .image) || type.conforms(to: .movie) else { continue }
            let expanded = (path.removingPercentEncoding ?? path as String) as NSString
            let url = (expanded.isAbsolutePath ? URL(fileURLWithPath: expanded.expandingTildeInPath) : home.appendingPathComponent(expanded as String)).resolvingSymlinksInPath().standardizedFileURL
            guard url.path.hasPrefix(home.path + "/"), FileManager.default.isReadableFile(atPath: url.path), !found.contains(where: { $0.url == url }) else { continue }
            found.append(ReplyMedia(url: url, isVideo: type.conforms(to: .movie)))
        }
        return found
    }
}

struct ReplyMediaView: View {
    let text: String, folder: String
    /// Com dois bots ao mesmo tempo, o arquivo só chega à pasta quando eles terminam.
    let busy: Bool
    let en: Bool
    @State private var items: [ReplyMedia] = []
    @State private var all = false
    private static let first = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(all ? items : Array(items.prefix(Self.first))) { ReplyMediaTile(item: $0, en: en) }
            if !all, items.count > Self.first { Button(en ? "See \(items.count - Self.first) more" : "Ver mais \(items.count - Self.first)") { all = true }.buttonStyle(IslandActionStyle()).fixedSize() }
        }
        .task(id: "\(busy)\(text.count)") {
            let text = text, folder = folder
            let found = await Task.detached { ReplyMedia.find(text, in: folder) }.value
            if found != items { items = found }
        }
    }
}

private struct ReplyMediaTile: View {
    let item: ReplyMedia
    let en: Bool
    @State private var image: NSImage?
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let player { VideoPlayer(player: player).frame(width: 420, height: 236) }
                else if let image {
                    Button { item.isVideo ? play() : open() } label: {
                        Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 420, maxHeight: 320)
                            .overlay { if item.isVideo { Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white).frame(width: 48, height: 48).background(.black.opacity(0.55), in: Circle()) } }
                    }.buttonStyle(.plain).accessibilityLabel(item.isVideo ? (en ? "Play \(name)" : "Tocar \(name)") : (en ? "Open \(name)" : "Abrir \(name)"))
                }
            }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.12), lineWidth: 1).allowsHitTesting(false) }
                .contextMenu { actions }
            HStack(spacing: 8) {
                Text(verbatim: name).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).truncationMode(.middle)
                Menu { actions } label: { Image(systemName: "ellipsis").font(.system(size: 11)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(en ? "Options for \(name)" : "Opções de \(name)")
            }.frame(maxWidth: 420, alignment: .leading)
        }
        .task(id: item.id) { image = await Self.picture(item) }
        .onDisappear { player?.pause() }
    }
    private var name: String { item.url.lastPathComponent }
    @ViewBuilder private var actions: some View {
        Button(en ? "Open" : "Abrir") { open() }
        Button(en ? "Save as…" : "Salvar como…") { save() }
        Button(en ? "Copy" : "Copiar") { copy() }
        Button(en ? "Show in Finder" : "Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
    }
    private func play() { player = AVPlayer(url: item.url); player?.play() }
    private func open() { NSWorkspace.shared.open(item.url) }
    private func copy() { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([item.url as NSURL]) }
    private func save() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = name; panel.canCreateDirectories = true
        let source = item.url
        FilePanel.show(panel) {
            guard let target = panel.url, target != source else { return }
            do {
                if FileManager.default.fileExists(atPath: target.path) { _ = try FileManager.default.replaceItemAt(target, withItemAt: Self.copyAside(source)) }
                else { try FileManager.default.copyItem(at: source, to: target) }
            } catch { NSAlert(error: error).runModal() }
        }
    }
    /// Trocar um arquivo que já existe parte de uma cópia: o original do projeto nunca é movido.
    private static func copyAside(_ source: URL) throws -> URL {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + source.pathExtension)
        try FileManager.default.copyItem(at: source, to: copy); return copy
    }
    private static func picture(_ item: ReplyMedia) async -> NSImage? {
        let url = item.url
        if item.isVideo {
            let source = AVAssetImageGenerator(asset: AVURLAsset(url: url)); source.appliesPreferredTrackTransform = true; source.maximumSize = CGSize(width: 840, height: 840)
            return (try? await source.image(at: .zero).image).map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 2, height: $0.height / 2)) }
        }
        let small = await Task.detached { () -> CGImage? in
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 840] as CFDictionary
            return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
        }.value
        return small.map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 2, height: $0.height / 2)) }
    }
}
