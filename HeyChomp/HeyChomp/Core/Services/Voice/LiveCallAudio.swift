import AVFoundation
import WebKit

/// De onde vem o som de uma chamada: deste aparelho, ou do iPhone que ligou.
@MainActor protocol CallSound: AnyObject {
    var onLevel: ((_ person: Double, _ voice: Double) -> Void)? { get set }
    var onDrop: (() -> Void)? { get set }
    func offer() async throws -> String
    func accept(_ answer: String) async throws
    func mute(_ on: Bool)
    func close()
}

/// O som da chamada: o microfone entra, a voz sai. É o WebRTC do próprio sistema (WebKit), que já
/// tira o eco da voz que sai pela caixa do aparelho. Só esta página, escrita aqui, roda nele.
@MainActor final class LiveCallAudio: NSObject, CallSound, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
    enum Trouble: Error { case microphone, line }

    let view: WKWebView
    /// De 0 a 1: quanto a pessoa e a voz estão soando agora.
    var onLevel: ((_ person: Double, _ voice: Double) -> Void)?
    var onDrop: (() -> Void)?
    /// O que se ouve, direto da ligação: no iPhone o texto não passa pelo iCloud.
    var onWords: ((_ words: String, _ person: Bool) -> Void)?
    /// A voz passou um pedido para a equipe.
    var onAsked: (() -> Void)?
    var allowed: () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) }
    /// Som gravado no lugar do microfone, para os testes. Nesse caso nada toca no Mac.
    private let recording: Data?
    private var ready: CheckedContinuation<Void, Never>?
    /// Depois de desligar, este som não abre mais. Cada chamada cria o seu.
    private var closed = false

    init(recording: Data? = nil, configure: (WKWebViewConfiguration) -> Void = { _ in }) {
        self.recording = recording
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.mediaTypesRequiringUserActionForPlayback = []
        #if os(iOS)
        setup.allowsInlineMediaPlayback = true
        #endif
        configure(setup)
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: setup)
        super.init()
        setup.userContentController.add(Relay(self), name: "line")
        view.uiDelegate = self; view.navigationDelegate = self
    }

    /// Abre o microfone e devolve a oferta que vai para o outro lado.
    func offer() async throws -> String {
        if recording == nil {
            guard await allowed() else { throw Trouble.microphone }
        }
        try stillOn()
        await withCheckedContinuation { ready = $0; view.loadHTMLString(Self.page, baseURL: URL(string: "https://localhost/")) }
        try stillOn()
        let made: Any?
        do {
            made = try await view.callAsyncJavaScript("return await open(sound)", arguments: ["sound": recording?.base64EncodedString() ?? ""], contentWorld: .page)
        } catch { throw recording == nil ? Trouble.microphone : Trouble.line }
        guard let sdp = made as? String, !sdp.isEmpty else { throw Trouble.line }
        return sdp
    }

    /// A permissão e a página podem responder depois de a pessoa desligar.
    private func stillOn() throws {
        if closed || Task.isCancelled { throw CancellationError() }
    }

    func accept(_ answer: String) async throws {
        do { _ = try await view.callAsyncJavaScript("await accept(sdp); return 1", arguments: ["sdp": answer], contentWorld: .page) }
        catch { throw Trouble.line }
    }

    func mute(_ on: Bool) { view.evaluateJavaScript("mute(\(on)); 0") }

    #if os(macOS)
    /// O WebKit só abre o microfone e só mantém o som numa página à vista: uma janela encoberta conta
    /// como escondida e o pedido fica parado. Esta tem dois pontos, não se vê nem recebe clique, e fica por cima.
    static func window(for view: NSView) -> NSPanel {
        let corner = NSScreen.main?.frame.origin ?? .zero
        let panel = NSPanel(contentRect: CGRect(x: corner.x, y: corner.y, width: 2, height: 2), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false; panel.alphaValue = 0.01; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = view; panel.orderFrontRegardless()
        return panel
    }
    #endif

    /// Solta o microfone na hora: a página inteira vai embora.
    func close() {
        closed = true
        onLevel = nil; onDrop = nil; onWords = nil; onAsked = nil
        view.evaluateJavaScript("shut(); 0")
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        view.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let person = body["person"] as? Double, let voice = body["voice"] as? Double { onLevel?(min(1, person), min(1, voice)) }
        if body["drop"] != nil { onDrop?() }
        if let words = body["words"] as? String, let mine = body["mine"] as? Bool { onWords?(words, mine) }
        if body["asked"] != nil { onAsked?() }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { ready?.resume(); ready = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { ready?.resume(); ready = nil }
    /// Só o microfone, só para esta página, e só depois de o macOS já ter dito sim.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(!closed && type == .microphone && frame.isMainFrame && origin.host == "localhost" ? .grant : .deny)
    }

    /// O WebKit segura quem recebe as mensagens; sem isto a chamada nunca sairia da memória.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var target: LiveCallAudio?
        init(_ target: LiveCallAudio) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }

    private static let page = """
    <!doctype html><meta charset="utf-8"><audio id="out" autoplay></audio><script>
    let pc, ac, mic, src, tick; const tell = o => webkit.messageHandlers.line.postMessage(o);
    const meter = stream => { const a = ac.createAnalyser(); a.fftSize = 512; ac.createMediaStreamSource(stream).connect(a); const z = ac.createGain(); z.gain.value = 0; a.connect(z); z.connect(ac.destination);
      const d = new Float32Array(512); return () => { a.getFloatTimeDomainData(d); let s = 0; for (const v of d) s += v * v; return Math.sqrt(s / 512) * 4 } };
    async function open(sound) {
      ac = new AudioContext();
      if (sound) {
        const raw = Uint8Array.from(atob(sound), c => c.charCodeAt(0)), pcm = new Int16Array(raw.buffer);
        const b = ac.createBuffer(1, pcm.length, 24000), f = b.getChannelData(0); for (let i = 0; i < pcm.length; i++) f[i] = pcm[i] / 32768;
        const d = ac.createMediaStreamDestination(); src = ac.createBufferSource(); src.buffer = b; src.connect(d); mic = d.stream;
      } else mic = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true } });
      pc = new RTCPeerConnection(); mic.getTracks().forEach(t => pc.addTrack(t, mic));
      const events = pc.createDataChannel('oai-events'); events.onopen = () => { if (src) setTimeout(() => src.start(), 600) };
      events.onmessage = e => { let m; try { m = JSON.parse(e.data) } catch { return }
        if (m.type === 'input_transcript.added' || m.type === 'output_transcript.added') tell({ words: String((m.item && m.item.text) || ''), mine: m.type[0] === 'i' });
        if (m.type === 'delegation.created') tell({ asked: 1 }) };
      const person = meter(mic); let voice = () => 0;
      pc.ontrack = e => { const s = e.streams[0] || new MediaStream([e.track]), o = document.getElementById('out');
        o.muted = !!sound; o.srcObject = s; o.play().catch(() => {}); voice = meter(s) };
      pc.onconnectionstatechange = () => { if (['failed', 'closed'].includes(pc.connectionState)) tell({ drop: 1 }) };
      tick = setInterval(() => tell({ person: mic.getAudioTracks()[0].enabled ? person() : 0, voice: voice() }), 90);
      await pc.setLocalDescription(await pc.createOffer());
      await new Promise(done => { if (pc.iceGatheringState === 'complete') done(); pc.onicegatheringstatechange = () => pc.iceGatheringState === 'complete' && done(); setTimeout(done, 2500) });
      return pc.localDescription.sdp;
    }
    const accept = sdp => pc.setRemoteDescription({ type: 'answer', sdp });
    const mute = on => mic && mic.getAudioTracks().forEach(t => t.enabled = !on);
    function shut() { clearInterval(tick); mic && mic.getTracks().forEach(t => t.stop()); pc && pc.close(); ac && ac.close() }
    </script>
    """
}
