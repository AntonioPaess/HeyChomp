import AppKit
import SwiftUI
import Testing


extension LogicTests {
@Suite struct FilePanelTests {
    /// O pedido vai em uma linha só: uma quebra no nome do arquivo não pode virar outro pedido.
    @Test func requestStaysOnOneLine() throws {
        let data = try JSONEncoder().encode(FileAsk(save: true, types: ["public.png"], name: "a\nb'); fim"))
        #expect(!data.contains(0x0A))
        #expect(try JSONDecoder().decode(FileAsk.self, from: data).name == "a\nb'); fim")
    }

    /// Roda o ajudante de verdade, sem abrir janela: com a entrada fechada, ele sai sozinho e sem erro.
    @Test func helperIsAValidScript() async throws {
        let process = Process(), errors = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        // Tudo antes do primeiro pedido, menos criar a janela, que depende do iCloud Drive da máquina.
        process.arguments = ["-l", "JavaScript", "-e", FilePanel.script.replacingOccurrences(of: "let spare = $.NSOpenPanel.openPanel", with: "let spare = null")]
        process.standardInput = FileHandle.nullDevice; process.standardOutput = FileHandle.nullDevice; process.standardError = errors
        try process.run()
        let said = try await Task.detached { try errors.fileHandleForReading.readToEnd() ?? Data() }.value
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(String(decoding: said, as: UTF8.self))")
    }

    /// Nenhuma tela volta a criar o seletor dentro do app: é isso que trava tudo na primeira vez.
    @Test func noScreenCreatesThePanelItself() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "HeyChomp")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" && $0.lastPathComponent != "FilePanel.swift" } ?? []
        #expect(files.count > 100)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for banned in ["NSOpenPanel(", "NSSavePanel(", ".fileImporter(", ".fileExporter("] { #expect(!text.contains(banned), "\(file.lastPathComponent): \(banned)") }
        }
    }

    @MainActor @Test func attachPanelDrawsInBothThemes() throws {
        let seats = [AccessSeat(id: "ada", name: "Ada", face: .team(.ada), level: .allowed) { _ in }, AccessSeat(id: "rita", name: "Rita", face: .team(.rita), level: .askAlways) { _ in },
                     AccessSeat(id: "dev", name: "Dev", face: .bot(BotLook()), level: .readAllowed) { _ in }]
        for scheme in [ColorScheme.dark, .light] {
            let board = HStack(alignment: .top, spacing: 16) {
                AttachPanel(photos: true, en: false, seats: { [seats[0]] }, files: {}, folder: {})
                AttachPanel(photos: true, en: false, seats: { seats }, files: {}, folder: {}, page: .people)
                AttachPanel(photos: true, en: false, seats: { seats }, files: {}, folder: {}, page: .person("ada"))
            }.padding(20).background(CompanionStyle.background).environment(\.colorScheme, scheme)
            let host = NSHostingView(rootView: board); host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            host.frame = CGRect(origin: .zero, size: host.fittingSize); host.layoutSubtreeIfNeeded()
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds)); host.cacheDisplay(in: host.bounds, to: image)
            #expect(host.fittingSize.width > 900)
            if let folder = ProcessInfo.processInfo.environment["HEYCHOMP_PRINTS"] { try image.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "mais-\(scheme == .dark ? "escuro" : "claro").png")) }
        }
    }
}
}
