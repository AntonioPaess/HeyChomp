#if canImport(LinkPresentation)
import ImageIO
import LinkPresentation
import SwiftUI

/// Um produto que a IA recomendou, com preço e a página da loja.
struct ReplyProduct: Equatable, Identifiable, Sendable {
    var name: String
    var price: String
    var url: URL
    var id: String { url.absoluteString }
    var store: String {
        let host = url.host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Só item de lista ou linha de tabela que tenha preço e link: fonte de notícia não vira produto.
    static func find(_ text: String) -> [ReplyProduct] {
        var found: [ReplyProduct] = [], inCode = false
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle() }
            guard !inCode, line.hasPrefix("|") || line.firstMatch(of: /^(?:[-*+•]|\d+[.)])\s/) != nil,
                  let link = line.firstMatch(of: /\[([^\]]+)\]\((https:\/\/[^\s)]+)\)/), let url = URL(string: String(link.2)), isPublic(url),
                  let price = line.firstMatch(of: /(?:R\$|US\$|€|£|\$)\s?\d[\d.,]*(?:\s?(?:a|até|to|-|–)\s?(?:R\$|US\$|€|£|\$)?\s?\d[\d.,]*)?/) else { continue }
            var name = line.firstMatch(of: /\*\*([^*]+)\*\*/).map { String($0.1) } ?? String(link.1)
            if let linked = name.firstMatch(of: /\[([^\]]+)\]/) { name = String(linked.1) }
            if let cut = name.firstIndex(where: { $0 == "(" || $0 == ":" }), cut > name.startIndex { name = String(name[..<cut]) }
            name = name.trimmingCharacters(in: .whitespaces)
            let product = ReplyProduct(name: name, price: String(price.0).trimmingCharacters(in: CharacterSet(charactersIn: " .,")), url: url)
            if !name.isEmpty, !found.contains(where: { $0.url == url }) { found.append(product) }
        }
        return Array(found.prefix(8))
    }

    /// Só site público. O endereço veio de um texto da IA: nada da rede de casa nem do próprio aparelho.
    static func isPublic(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user() == nil, url.port == nil || url.port == 443, let host = url.host()?.lowercased(), host.contains("."), !host.contains(":") else { return false }
        return host.firstMatch(of: /^[\d.]+$/) == nil && ![".local", ".internal", ".lan", ".home", ".localhost"].contains { host.hasSuffix($0) }
    }
}

/// A foto que a própria loja publica para quem compartilha a página.
actor ProductPages {
    struct Page: Sendable { var photo: Data?; var isGone = false }
    static let shared = ProductPages()
    private var known: [URL: Page] = [:]
    private let session: URLSession = {
        let rules = URLSessionConfiguration.ephemeral
        rules.timeoutIntervalForRequest = 12; rules.httpCookieStorage = nil; rules.httpShouldSetCookies = false
        return URLSession(configuration: rules)
    }()

    func page(_ link: URL) async -> Page {
        // Sem o que vem depois do "?": o app abre a página sozinho, e um texto malicioso não pode usar isso para levar dados embora.
        var parts = URLComponents(url: link, resolvingAgainstBaseURL: false)
        parts?.query = nil; parts?.fragment = nil
        guard let url = parts?.url, url.absoluteString.count <= 300, ReplyProduct.isPublic(url) else { return Page() }
        if let page = known[url] { return page }
        var page = Page()
        if let (data, answer) = try? await session.data(from: url), let status = (answer as? HTTPURLResponse)?.statusCode {
            page.isGone = status == 404 || status == 410
            if status == 200, let photo = Self.photo(in: String(decoding: data.prefix(1_500_000), as: UTF8.self), page: url) { page.photo = await image(photo) }
        }
        if page.photo == nil, !page.isGone { page.photo = await Self.preview(url) }
        if !Task.isCancelled { if known.count > 80 { known = [:] }; known[url] = page }
        return page
    }

    private func image(_ url: URL) async -> Data? {
        guard ReplyProduct.isPublic(url), let (data, answer) = try? await session.data(from: url), (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000 else { return nil }
        return data
    }

    static func photo(in html: String, page: URL) -> URL? {
        for tag in html.matches(of: /<meta\s[^>]*>/.ignoresCase()) {
            let text = String(tag.0)
            guard text.firstMatch(of: /(?:property|name)\s*=\s*["'](?:og:image|og:image:secure_url|twitter:image)["']/.ignoresCase()) != nil,
                  let content = text.firstMatch(of: /content\s*=\s*["']([^"']+)["']/.ignoresCase()) else { continue }
            let address = String(content.1).replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "http://", with: "https://", options: .anchored)
            if let url = URL(string: address, relativeTo: page)?.absoluteURL { return url }
        }
        return nil
    }

    @MainActor private static func preview(_ url: URL) async -> Data? {
        let provider = LPMetadataProvider()
        provider.timeout = 12
        guard let images = try? await provider.startFetchingMetadata(for: url).imageProvider else { return nil }
        return await withCheckedContinuation { done in
            images.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in done.resume(returning: data) }
        }
    }

    static func thumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary)
    }
}

/// Os produtos da resposta lado a lado: foto, nome, preço e loja. Tocar abre a página.
struct ReplyProductsView: View {
    let products: [ReplyProduct]
    let en: Bool
    let size: CGFloat
    let ink: Color, muted: Color, line: Color, fill: Color

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(products) { ProductCard(product: $0, en: en, size: size, ink: ink, muted: muted, line: line, fill: fill) }
            }.padding(.vertical, 2)
        }
    }
}

private struct ProductCard: View {
    let product: ReplyProduct
    let en: Bool
    let size: CGFloat
    let ink: Color, muted: Color, line: Color, fill: Color
    @Environment(\.openURL) private var openURL
    @State private var photo: CGImage?
    @State private var isGone = false

    var body: some View {
        Button { openURL(product.url) } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    line.opacity(0.5)
                    if let photo { Image(decorative: photo, scale: 2).resizable().scaledToFill().transition(.opacity) } else { Image(systemName: "bag").font(.system(size: 22, weight: .light)).foregroundStyle(muted) }
                }.frame(width: size * 12.5, height: size * 9).clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: product.name).font(.system(size: size, weight: .medium)).foregroundStyle(ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    Text(verbatim: product.price).font(.system(size: size)).foregroundStyle(ink)
                    HStack(spacing: 4) {
                        Text(verbatim: isGone ? (en ? "Page not found" : "Página não encontrada") : product.store).lineLimit(1)
                        Spacer(minLength: 0)
                        if !isGone { Image(systemName: "arrow.up.right").font(.system(size: size * 0.7)) }
                    }.font(.system(size: size * 0.87)).foregroundStyle(muted)
                }.padding(10)
            }
            .frame(width: size * 12.5).background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(line, lineWidth: 1) }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(product.name), \(product.price), \(product.store)").accessibilityHint(en ? "Opens the store page" : "Abre a página da loja")
        .task(id: product.url) {
            let page = await ProductPages.shared.page(product.url)
            isGone = page.isGone
            if let data = page.photo, let image = ProductPages.thumbnail(data) { withAnimation(.easeOut(duration: 0.25)) { photo = image } }
        }
    }
}
#endif
