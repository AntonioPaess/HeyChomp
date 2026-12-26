import AVFoundation
import ImageIO
import Speech
import UniformTypeIdentifiers

enum AttachmentFailure: LocalizedError {
    case image, audio, silence, needsNewerSystem, needsEngine, tooMany(Int)
    var errorDescription: String? {
        switch self {
        case .image: tr("Esta imagem não pôde ser aberta.", "This image couldn't be opened.")
        case .audio: tr("Este áudio não pôde ser transcrito.", "This audio couldn't be transcribed.")
        case .silence: tr("Não encontrei fala neste áudio.", "I found no speech in this audio.")
        case .needsNewerSystem: tr("Transcrever arquivos de áudio precisa do macOS 26.", "Transcribing audio files needs macOS 26.")
        case .needsEngine: tr("Para mandar imagens e áudios, ligue o motor de agentes em Ajustes, Modelos de IA.", "To send images and audio, turn on the agent engine in Settings, AI models.")
        case .tooMany(let limit): tr("Cabem até \(limit) arquivos por mensagem.", "Up to \(limit) files per message.")
        }
    }
}

extension CompanionDocument {
    static let readable: [UTType] = [.pdf, .plainText, .sourceCode, .json, .commaSeparatedText]
    static let attachable: [UTType] = [.image, .audio] + readable
    /// Quando a pessoa manda só os arquivos.
    static let bareRequest = "Veja o que anexei."
    /// Sem marca de página quando só há uma.
    var plainText: String { pages.count == 1 ? pages[0] : text }
    /// Por mensagem.
    static let limit = 6

    /// Documento, imagem (reduzida) ou áudio (transcrito neste Mac).
    static func load(_ url: URL, language: String) async throws -> Self {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true {
            return try await Task.detached(priority: .userInitiated) { try image(url) }.value
        }
        if type?.conforms(to: .audio) == true {
            let scope = url.startAccessingSecurityScopedResource(); defer { if scope { url.stopAccessingSecurityScopedResource() } }
            let text = try await transcribe(url, language: language)
            return Self(name: url.lastPathComponent, pages: [String(text.prefix(120_000))], truncated: text.count > 120_000, kind: .audio)
        }
        return try await Task.detached(priority: .userInitiated) { try read(url) }.value
    }

    static func image(_ url: URL) throws -> Self {
        let scope = url.startAccessingSecurityScopedResource(); defer { if scope { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw AttachmentFailure.image }
        return try image(source, name: url.lastPathComponent)
    }
    static func image(_ data: Data, name: String) throws -> Self {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw AttachmentFailure.image }
        return try image(source, name: name)
    }
    /// JPEG de até 1600 px sobre branco: texto de captura continua legível e a localização da foto não vai junto.
    private static func image(_ source: CGImageSource, name: String) throws -> Self {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let canvas = CGContext(data: nil, width: small.width, height: small.height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw AttachmentFailure.image }
        let area = CGRect(x: 0, y: 0, width: small.width, height: small.height)
        canvas.setFillColor(CGColor(gray: 1, alpha: 1)); canvas.fill(area); canvas.draw(small, in: area)
        let data = NSMutableData()
        guard let flat = canvas.makeImage(), let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw AttachmentFailure.image }
        CGImageDestinationAddImage(target, flat, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw AttachmentFailure.image }
        return Self(name: name, pages: [], truncated: false, kind: .image, image: data as Data)
    }

    private static func transcribe(_ url: URL, language: String) async throws -> String {
        guard #available(macOS 26.0, *), SpeechTranscriber.isAvailable else { throw AttachmentFailure.needsNewerSystem }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { throw AttachmentFailure.audio }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
        // O modelo de fala é do macOS; só baixa se este Mac ainda não tiver o idioma.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
        guard let file = try? AVAudioFile(forReading: url) else { throw AttachmentFailure.audio }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let heard = transcriber.results.reduce(into: "") { $0 += String($1.text.characters) }
        if let end = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: end) }
        else { await analyzer.cancelAndFinishNow() }
        let text = try await heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AttachmentFailure.silence }
        return text
    }
}
