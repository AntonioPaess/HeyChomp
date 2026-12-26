import AppKit
import AVFoundation
@preconcurrency import ScreenCaptureKit
import SwiftUI

private final class LessonPanel: NSPanel {
    var clicked: ((CGPoint) -> Void)?, escaped: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { escaped?() }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { escaped?(); return }
        if event.type == .leftMouseDown { clicked?(CGPoint(x: event.locationInWindow.x, y: frame.height - event.locationInWindow.y)); return }
        super.sendEvent(event)
    }
}

/// Mostra uma aula. O app usa o `LessonPlayer`; os testes, um de mentira.
@MainActor protocol LessonShowing: AnyObject {
    func show(_ lesson: Lesson, english: Bool, voice: SigVoiceConfiguration, started: @escaping @MainActor () -> Void, finished: @escaping @MainActor (Bool) -> Void)
    func stop()
}

/// Passa uma aula por cima da tela. As janelas da pessoa nunca se mexem: o final suga uma foto delas,
/// que fica só na memória e some junto com a aula.
@MainActor final class LessonPlayer: ObservableObject {
    static let shared = LessonPlayer()
    @Published private(set) var isPlaying = false
    /// Gravando as falas antes de abrir a aula.
    @Published private(set) var isPreparing = false
    private var audio: AVAudioPlayer?
    private var recording: (key: String, task: Task<LessonTake?, Never>)?

    /// Adianta as falas enquanto a pessoa ainda lê o passo. Pode ser chamado mais de uma vez.
    func prepare(_ lesson: Lesson, english: Bool, voice: SigVoiceConfiguration) {
        let key = "\(english)|\(voice.enabled)|\(voice.voiceIdentifier ?? "")|\(voice.rate)|\(lesson.lines.map { $0.text(english) }.hashValue)"
        guard recording?.key != key else { return }
        recording?.task.cancel()
        recording = (key, Task { await LessonVoices.record(lesson, english: english, voice: voice) })
    }
    private var panel: LessonPanel?, run: Task<Void, Never>?, finished: (@MainActor @Sendable (Bool) -> Void)?

    /// `finished` recebe se a aula foi até o fim.
    func play(_ lesson: Lesson, english: Bool, calm: Bool, voice: SigVoiceConfiguration, over window: NSWindow? = nil, started: (@MainActor () -> Void)? = nil, finished: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        guard !isPlaying, !isPreparing else { return }
        prepare(lesson, english: english, voice: voice)
        isPreparing = true
        run = Task { [weak self] in
            let take = await self?.recording?.task.value
            guard let self, !Task.isCancelled else { return }
            // Gravação sem a voz de sempre não fica guardada: da próxima vez, tenta a internet de novo.
            if voice.voiceIdentifier == SigVoiceCatalog.antonio, take?.online != true { recording = nil }
            let shown = calm ? lesson.calm() : lesson
            await start(shown, english: english, calm: calm, take: take, volume: voice.volume, over: window, started: started, finished: finished)
        }
    }
    /// Quem pede menos movimento em algum lugar, no app ou no Mac, recebe a aula parada.
    var calms: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func start(_ lesson: Lesson, english: Bool, calm: Bool, take: LessonTake?, volume: Float, over window: NSWindow?, started: (@MainActor () -> Void)?, finished: (@MainActor @Sendable (Bool) -> Void)?) async {
        guard let screen = window?.screen ?? NSApp.keyWindow?.screen ?? NSScreen.main else { isPreparing = false; finished?(false); return }
        let notch = NotchGeometry(screen: screen, compact: true)
        let space = LessonSpace(screen: screen.frame.size, notchWidth: notch.cutoutWidth, notchHeight: notch.cutoutHeight)
        let stage = LessonStage(lesson: lesson, space: space, english: english, spoken: take?.durations ?? [])
        if let take {
            let cues = stage.cues
            let track = await Task.detached(priority: .userInitiated) { LessonSoundtrack.wav(LessonSoundtrack.render(cues, take)) }.value
            guard !Task.isCancelled else { return }
            audio = try? AVAudioPlayer(data: track); audio?.volume = volume; audio?.prepareToPlay()
        }
        isPreparing = false
        let began = Date().addingTimeInterval(0.08)
        let panel = LessonPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        // Acima da ilha de verdade, que fica no mesmo lugar da ilha da aula.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .fullScreenDisallowsTiling, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: LessonStageView(stage: stage, began: began, calm: calm))
        host.sizingOptions = []; panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.escaped = { [weak self] in self?.stop() }
        panel.clicked = { [weak self] point in
            // Na aula, só o xis fecha. No final a gaveta pode ter sido sugada: qualquer clique fecha.
            if space.closeButton.contains(point) || Date().timeIntervalSince(began) >= stage.escapes { self?.stop() }
        }
        self.panel = panel; self.finished = finished; isPlaying = true
        if let audio { audio.play(atTime: audio.deviceCurrentTime + 0.08) }
        panel.makeKeyAndOrderFront(nil)
        started?()
        run = Task { [weak self, weak panel] in
            do {
                if stage.escapes.isFinite {
                    try await Task.sleep(for: .seconds(stage.escapes))
                    guard let panel else { return }
                    let photo = await Self.desktop(of: screen, without: panel)
                    try Task.checkCancellation()
                    stage.setDesktop(photo ?? Self.ownWindows(on: screen, without: panel))
                }
                try await Task.sleep(for: .seconds(max(0, stage.length - Date().timeIntervalSince(began))))
            } catch { return }
            self?.close(completed: true)
        }
    }
    func stop() { close(completed: false) }

    private func close(completed: Bool) {
        if isPreparing { run?.cancel(); run = nil; isPreparing = false; audio = nil; return }
        guard isPlaying, let panel else { return }
        if let audio { audio.setVolume(0, fadeDuration: 0.25); Task { try? await Task.sleep(for: .milliseconds(300)); audio.stop() } }
        audio = nil
        run?.cancel(); run = nil; isPlaying = false; self.panel = nil
        let done = finished; finished = nil
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in context.duration = 0.3; panel.animator().alphaValue = 0 }) {
            Task { @MainActor in panel.contentView = nil; panel.close(); done?(completed) }
        }
    }

    /// Uma foto da tela, só com a permissão que já existe. Nunca pede nem grava.
    private static func desktop(of screen: NSScreen, without panel: NSWindow) async -> CGImage? {
        guard CGPreflightScreenCaptureAccess(), let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else { return nil }
        let id = CGWindowID(panel.windowNumber), filter = SCContentFilter(display: display, excludingWindows: content.windows.filter { $0.windowID == id })
        let config = SCStreamConfiguration(), scale = min(1.5, screen.backingScaleFactor)
        config.width = Int(Double(display.width) * scale); config.height = Int(Double(display.height) * scale)
        config.showsCursor = false; config.capturesAudio = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Sem a permissão de tela: um fundo escuro com as janelas do próprio HeyChomp.
    private static func ownWindows(on screen: NSScreen, without panel: NSWindow) -> CGImage? {
        let w = Int(screen.frame.width), h = Int(screen.frame.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.075, green: 0.078, blue: 0.094, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for window in NSApp.windows where window !== panel && window.isVisible && window.styleMask.contains(.titled) && window.screen == screen {
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let image = rep.cgImage { context.draw(image, in: window.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)) }
        }
        return context.makeImage()
    }
}

extension LessonPlayer: LessonShowing {
    func show(_ lesson: Lesson, english: Bool, voice: SigVoiceConfiguration, started: @escaping @MainActor () -> Void, finished: @escaping @MainActor (Bool) -> Void) {
        stop()
        play(lesson, english: english, calm: calms(), voice: voice, started: started) { finished($0) }
    }
}
