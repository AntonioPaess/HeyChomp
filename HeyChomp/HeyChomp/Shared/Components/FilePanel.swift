import AppKit
import SwiftUI

/// O que o seletor de arquivos deve deixar a pessoa escolher.
struct FileAsk: Codable, Equatable, Sendable {
    var save = false
    var files = true
    var folders = false
    var many = false
    /// Identificadores de tipo. Vazio aceita qualquer arquivo.
    var types: [String] = []
    var prompt: String?
    var name: String?
}

/// O seletor de arquivos do Mac, num processo à parte.
///
/// O macOS só deixa criar essa janela na linha principal de um app e, na primeira vez, a criação espera o
/// iCloud Drive responder. Medido em 29/12/2026: de 1 a 34 segundos com tudo parado. Aqui quem espera é o
/// ajudante; o app continua andando e avisa que está abrindo.
@MainActor final class FilePanel: ObservableObject {
    static let shared = FilePanel()
    /// Já faz meio segundo que a pessoa pediu e a janela ainda não apareceu.
    @Published private(set) var isOpening = false
    @Published var failed = false
    private var helper: Process?
    private var input: FileHandle?
    private var pending: (([URL]) -> Void)?
    private var isShown = false
    private var rest: Task<Void, Never>?
    private var notice: Task<Void, Never>?

    /// O ajudante fica pronto por este tempo depois do último uso, para a próxima vez abrir na hora.
    static let idle = Duration.seconds(600)

    static func show(_ ask: FileAsk, _ done: @escaping ([URL]) -> Void) { shared.show(ask, done) }

    /// Começa a preparar a janela antes do clique.
    func warm() { if helper == nil { start() }; settle() }

    func show(_ ask: FileAsk, _ done: @escaping ([URL]) -> Void) {
        // Já há uma janela aberta: traz para a frente em vez de abrir outra.
        if pending != nil { if isShown { front() }; return }
        failed = false
        if helper == nil { start() }
        guard let input, var line = try? JSONEncoder().encode(ask) else { failed = true; return }
        line.append(0x0A)
        do { try input.write(contentsOf: line) } catch { stop(); failed = true; return }
        pending = done; rest?.cancel()
        notice = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled, let self, self.pending != nil, !self.isShown { self.isOpening = true }
        }
    }

    /// A pessoa desistiu de esperar.
    func cancel() { stop() }

    private func start() {
        let process = Process(), wants = Pipe(), says = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", Self.script]
        process.standardInput = wants; process.standardOutput = says; process.standardError = FileHandle.nullDevice
        // Escrever para um ajudante que caiu não pode derrubar o app.
        _ = fcntl(wants.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { return }
        helper = process; input = wants.fileHandleForWriting
        let reader = says.fileHandleForReading
        Task { [weak self] in
            do { for try await line in reader.bytes.lines { self?.heard(line, from: process) } } catch {}
            self?.ended(process)
        }
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(self, selector: #selector(quit), name: NSApplication.willTerminateNotification, object: nil)
    }
    @objc private func quit() { stop() }

    private func heard(_ line: String, from process: Process) {
        guard process === helper, let answer = try? JSONDecoder().decode(Answer.self, from: Data(line.utf8)) else { return }
        if answer.shown == true { isShown = true; isOpening = false; front(); return }
        guard let paths = answer.paths, let done = pending else { return }
        clear(); settle()
        NSApp?.activate()
        if !paths.isEmpty { done(paths.map { URL(filePath: $0) }) }
    }
    private func ended(_ process: Process) {
        guard process === helper else { return }
        let waited = pending != nil
        stop(); if waited { failed = true }
    }
    private func front() {
        guard let helper, let app = NSRunningApplication(processIdentifier: helper.processIdentifier) else { return }
        NSApp?.yieldActivation(to: app); app.activate(from: .current)
    }
    private func clear() { pending = nil; isShown = false; isOpening = false; notice?.cancel(); notice = nil }
    private func stop() {
        clear(); rest?.cancel(); rest = nil
        let old = helper; helper = nil; input = nil
        if old?.isRunning == true { old?.terminate() }
    }
    private func settle() {
        rest?.cancel()
        rest = Task { [weak self] in
            try? await Task.sleep(for: Self.idle)
            if !Task.isCancelled, let self, self.pending == nil { self.stop() }
        }
    }

    struct Answer: Codable { var shown: Bool?; var paths: [String]? }

    /// Um pedido por linha na entrada, uma resposta por linha na saída. Sai sozinho quando o app fecha.
    nonisolated static let script = """
    ObjC.import('AppKit');
    function run() {
      const input = $.NSFileHandle.fileHandleWithStandardInput, output = $.NSFileHandle.fileHandleWithStandardOutput;
      const say = (value) => output.writeData($(JSON.stringify(value) + '\\n').dataUsingEncoding($.NSUTF8StringEncoding));
      const app = $.NSApplication.sharedApplication;
      app.setActivationPolicy($.NSApplicationActivationPolicyAccessory);
      let spare = $.NSOpenPanel.openPanel, buffer = '';
      while (true) {
        let end;
        while ((end = buffer.indexOf('\\n')) < 0) {
          const data = input.availableData;
          if (data.length == 0) return;
          buffer += ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding));
        }
        const ask = JSON.parse(buffer.slice(0, end)); buffer = buffer.slice(end + 1);
        const panel = ask.save ? $.NSSavePanel.savePanel : spare;
        if (!ask.save) { panel.canChooseFiles = ask.files; panel.canChooseDirectories = ask.folders; panel.allowsMultipleSelection = ask.many; }
        panel.canCreateDirectories = ask.save || ask.folders;
        const types = ask.types.map((id) => $.NSClassFromString('UTType').typeWithIdentifier(id)).filter((type) => !type.isNil());
        if (types.length > 0) panel.allowedContentTypes = $(types);
        if (ask.prompt) panel.prompt = ask.prompt;
        if (ask.name) panel.nameFieldStringValue = ask.name;
        panel.level = 8;
        panel.collectionBehavior = $.NSWindowCollectionBehaviorMoveToActiveSpace | $.NSWindowCollectionBehaviorFullScreenAuxiliary;
        say({ shown: true });
        app.activateIgnoringOtherApps(true);
        const paths = [];
        if (panel.runModal == $.NSModalResponseOK) {
          const urls = ask.save ? $.NSArray.arrayWithObject(panel.URL) : panel.URLs;
          for (let i = 0; i < urls.count; i++) paths.push(ObjC.unwrap(urls.objectAtIndex(i).path));
        }
        panel.orderOut(null);
        say({ paths: paths });
        $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.2));
        if (!ask.save) spare = $.NSOpenPanel.openPanel;
      }
    }
    """
}

/// "Abrindo o Finder…", enquanto o macOS prepara a janela, ou o aviso de que ela não veio.
struct FilePanelNotice: View {
    let en: Bool
    @ObservedObject private var panel = FilePanel.shared
    var body: some View {
        if panel.isOpening || panel.failed {
            HStack(spacing: 10) {
                if panel.isOpening { ProgressView().controlSize(.small) }
                Text(verbatim: panel.failed ? (en ? "macOS didn't open the file window. Try again." : "O macOS não abriu a janela de arquivos. Tente de novo.")
                                            : (en ? "Opening Finder. You can keep using the app." : "Abrindo o Finder. Pode continuar usando o app."))
                Button(panel.failed ? "OK" : (en ? "Cancel" : "Cancelar")) { if panel.failed { panel.failed = false } else { panel.cancel() } }
                    .buttonStyle(IslandActionStyle())
            }
            .font(.system(size: 13)).foregroundStyle(CompanionStyle.ink)
            .padding(.leading, 14).padding(.trailing, 8).frame(height: 46)
            .background(CompanionStyle.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(CompanionStyle.edge.opacity(0.14), lineWidth: 0.75) }
            .padding(.bottom, 20).transition(.opacity)
        }
    }
}
