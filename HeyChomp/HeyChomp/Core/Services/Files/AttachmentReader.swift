import AVFoundation
import ImageIO
import Speech
import UniformTypeIdentifiers

enum AttachmentFailure: LocalizedError {
    case image, audio, video, folder, silence, needsNewerSystem, needsEngine, tooMany(Int)
    var errorDescription: String? {
        switch self {
        case .image: tr("Esta imagem não pôde ser aberta.", "This image couldn't be opened.")
        case .audio: tr("Este áudio não pôde ser transcrito.", "This audio couldn't be transcribed.")
        case .video: tr("Este vídeo não pôde ser aberto.", "This video couldn't be opened.")
        case .folder: tr("Esta pasta não pôde ser lida, ou está vazia.", "This folder couldn't be read, or it is empty.")
        case .silence: tr("Não encontrei fala neste áudio.", "I found no speech in this audio.")
        case .needsNewerSystem: tr("Transcrever arquivos de áudio precisa do macOS 26.", "Transcribing audio files needs macOS 26.")
        case .needsEngine: tr("Para mandar imagens e áudios, ligue o motor de agentes em Ajustes, Modelos de IA.", "To send images and audio, turn on the agent engine in Settings, AI models.")
        case .tooMany(let limit): tr("Cabem até \(limit) arquivos por mensagem.", "Up to \(limit) files per message.")
        }
    }
}

extension CompanionDocument {
    static let readable: [UTType] = [.pdf, .plainText, .sourceCode, .json, .commaSeparatedText]
    static let attachable: [UTType] = [.image, .movie, .audio] + readable
    /// Quando a pessoa manda só os arquivos.
    static let bareRequest = "Veja o que anexei."
    /// Sem marca de página quando só há uma.
    var plainText: String { pages.count == 1 ? pages[0] : text }
    /// Por mensagem.
    static let limit = 6

    /// Documento, pasta, imagem (reduzida), vídeo (quadros e fala) ou áudio (transcrito neste Mac).
    static func load(_ url: URL, language: String) async throws -> Self {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return try await Task.detached(priority: .userInitiated) { try folder(url) }.value
        }
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true {
            return try await Task.detached(priority: .userInitiated) { try image(url) }.value
        }
        if type?.conforms(to: .movie) == true { return try await video(url, language: language) }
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
        guard let flat = canvas.makeImage() else { throw AttachmentFailure.image }
        return Self(name: name, pages: [], truncated: false, kind: .image, image: try jpeg(flat))
    }
    private static func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw AttachmentFailure.image }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw AttachmentFailure.image }
        return data as Data
    }

    /// Nenhuma IA daqui recebe o vídeo inteiro: vai uma folha com quadros espalhados por ele e a fala transcrita.
    static func video(_ url: URL, language: String) async throws -> Self {
        let scope = url.startAccessingSecurityScopedResource(); defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { throw AttachmentFailure.video }
        let source = AVAssetImageGenerator(asset: asset)
        source.appliesPreferredTrackTransform = true; source.maximumSize = CGSize(width: 520, height: 520)
        let count = length < 4 ? 4 : 9, columns = count == 4 ? 2 : 3
        source.requestedTimeToleranceBefore = CMTime(seconds: length / Double(count) / 2, preferredTimescale: 600); source.requestedTimeToleranceAfter = source.requestedTimeToleranceBefore
        var frames: [CGImage] = [], times: [String] = []
        for index in 0..<count {
            let at = length * (Double(index) + 0.5) / Double(count)
            guard let frame = try? await source.image(at: CMTime(seconds: at, preferredTimescale: 600)).image else { continue }
            frames.append(frame); times.append(String(format: "%d:%02d", Int(at) / 60, Int(at) % 60))
        }
        guard let first = frames.first else { throw AttachmentFailure.video }
        let rows = (frames.count + columns - 1) / columns, gap = 6
        guard let canvas = CGContext(data: nil, width: columns * first.width + (columns - 1) * gap, height: rows * first.height + (rows - 1) * gap, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw AttachmentFailure.video }
        for (index, frame) in frames.enumerated() {
            canvas.draw(frame, in: CGRect(x: index % columns * (first.width + gap), y: (rows - 1 - index / columns) * (first.height + gap), width: first.width, height: first.height))
        }
        guard let sheet = canvas.makeImage() else { throw AttachmentFailure.video }
        let speech = await speech(in: asset, language: language)
        let text = "Vídeo \(url.lastPathComponent), \(Int(length.rounded())) segundos. A imagem com o mesmo nome é uma folha com \(frames.count) quadros, da esquerda para a direita e de cima para baixo, nos tempos \(times.joined(separator: ", ")). O que acontece entre eles não foi visto.\n"
            + (speech.map { "Fala transcrita: \($0)" } ?? "Sem fala reconhecida.")
        return Self(name: url.lastPathComponent, pages: [String(text.prefix(120_000))], truncated: text.count > 120_000, kind: .video, image: try jpeg(sheet))
    }
    /// A fala de um vídeo; sem trilha, sem fala ou sem o transcritor deste macOS, nada.
    private static func speech(in asset: AVURLAsset, language: String) async -> String? {
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty,
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { return nil }
        let sound = FileManager.default.temporaryDirectory.appendingPathComponent("fala-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: sound) }
        do { try await export.export(to: sound, as: .m4a); return try await transcribe(sound, language: language) } catch { return nil }
    }

    /// Uma pasta vai como lista de arquivos e o texto dos menores. Oculto fica de fora e segredo é tapado.
    static func folder(_ url: URL, budget: Int = 100_000) throws -> Self {
        let scope = url.startAccessingSecurityScopedResource(); defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw AttachmentFailure.folder }
        let home = url.resolvingSymlinksInPath().path, skipped: Set<String> = ["node_modules", "DerivedData", "Pods", "build", "dist", "vendor", "venv", "__pycache__"]
        var files: [(path: String, url: URL, size: Int)] = [], more = false
        while let item = walk.nextObject() as? URL {
            if skipped.contains(item.lastPathComponent) { walk.skipDescendants(); continue }
            guard let values = try? item.resourceValues(forKeys: keys), values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            guard files.count < 2_000 else { more = true; break }
            let path = item.resolvingSymlinksInPath().path
            files.append((path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : item.lastPathComponent, item, values.fileSize ?? 0))
        }
        guard !files.isEmpty else { throw AttachmentFailure.folder }
        files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        var bodies: [String] = [], left = budget, read = 0
        for file in files where file.size > 0 && file.size <= 40_000 {
            let type = UTType(filenameExtension: file.url.pathExtension)
            guard type.map({ $0.conforms(to: .text) || $0.conforms(to: .json) || $0.conforms(to: .xml) || $0.conforms(to: .yaml) }) == true,
                  let data = try? Data(contentsOf: file.url), let text = String(data: data, encoding: .utf8), text.count <= left else { continue }
            left -= text.count; read += 1
            bodies.append("=== \(file.path)\n" + SecretRedactor.redact(text))
        }
        let head = "Pasta \(url.lastPathComponent): \(more ? "mais de " : "")\(files.count) arquivos. Abaixo, a lista e o texto de \(read) deles; os outros são grandes, não são texto ou não couberam, e você não os leu."
        let list = files.map { "\($0.path) (\($0.size) bytes)" }.joined(separator: "\n")
        return Self(name: url.lastPathComponent + "/ · " + tr("\(read) de \(files.count) lidos", "\(read) of \(files.count) read"), pages: [([head, String(list.prefix(60_000))] + bodies).joined(separator: "\n\n")], truncated: more || read < files.count)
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
