import AVFoundation
import SwiftUI

/// Ligar o iPhone ao Mac, e o que passa entre os dois.
struct MacView: View {
    @Environment(AppModel.self) private var app
    @State private var scans = false
    @State private var unlinks = false

    var body: some View {
        @Bindable var mac = app.mac
        ScreenScroll {
            if let pairing = mac.pairing {
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle(title: pairing.mac, trailing: mac.phase == .talking ? tr("conversando", "talking") : mac.usage.map { Clock.ago($0.updatedAt, now: .now) })
                    if case .failed(let text) = mac.phase { Text(text).font(.footnote).foregroundStyle(Palette.muted) }
                    else { Text(tr("Ligado pela rede Wi-Fi, direto entre os dois aparelhos.", "Linked over Wi-Fi, straight between the two devices.")).font(.footnote).foregroundStyle(Palette.muted) }
                }
                .card()
                UsageLink()
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(tr("Enviar saúde para a Rita do Mac", "Send health to Rita on the Mac"), isOn: $mac.sharesHealth).font(.callout).disabled(!app.health.hasData && !mac.sharesHealth)
                    Text(tr("Sono, passos, coração e treinos vão direto para o seu Mac e ficam só nele. Ao desligar, o Mac apaga.", "Sleep, steps, heart and workouts go straight to your Mac and stay there. Turn it off and the Mac deletes them.")).font(.footnote).foregroundStyle(Palette.muted)
                }
                .card()
                Button(tr("Desligar deste Mac", "Unlink this Mac")) { unlinks = true }.buttonStyle(.chompLargeNeutral)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(title: tr("Ligue ao seu Mac", "Link to your Mac"))
                    Text(tr("No Mac, abra o HeyChomp, Ajustes, e toque em Ligar na linha iPhone. Depois leia o código que aparece lá. Os dois precisam estar no mesmo Wi-Fi.", "On your Mac, open HeyChomp, Settings, and click Link on the iPhone row. Then scan the code it shows. Both need the same Wi-Fi.")).font(.subheadline).foregroundStyle(Palette.muted)
                    if case .failed(let text) = mac.phase { Text(text).font(.footnote).foregroundStyle(Palette.warning) }
                    Button(mac.phase == .talking ? tr("Procurando o Mac", "Looking for the Mac") : tr("Ler o código", "Scan the code")) { scans = true }.buttonStyle(.chompLarge).disabled(mac.phase == .talking)
                }
                .card()
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(title: tr("O que você ganha", "What you get"))
                    ForEach([tr("Gasto de IA por projeto, bot, modelo e trabalho", "AI spending by project, bot, model and job"), tr("Limites do Claude Code, Codex e Antigravity", "Claude Code, Codex and Antigravity limits"), tr("Sua saúde na Rita do Mac, se quiser", "Your health with Rita on the Mac, if you want")], id: \.self) { ValueRow(title: $0) }
                }
                .card()
            }
        }
        .navigationTitle("Mac").navigationBarTitleDisplayMode(.inline)
        .refreshable { await mac.sync() }
        .sheet(isPresented: $scans) { ScanSheet { code in scans = false; Task { if await mac.pair(code) { Haptics.success() } } } }
        .alert(tr("Desligar deste Mac?", "Unlink this Mac?"), isPresented: $unlinks) {
            Button(tr("Desligar", "Unlink"), role: .destructive) { mac.unlink() }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: { Text(tr("Os gastos somem daqui. Para apagar a saúde guardada no Mac, desligue também por lá.", "The spending disappears from here. To delete the health kept on the Mac, unlink there too.")) }
    }
}

/// O total do mês, que abre os detalhes. Sem ligação, leva a ligar.
struct UsageLink: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        if app.mac.isLinked {
            Button { router.push(.usage) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(tr("Uso de IA neste mês", "AI usage this month")).font(.subheadline).foregroundStyle(Palette.muted); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted) }
                    Text(app.mac.usage?.total ?? tr("Ainda sem leitura", "No reading yet")).font(app.mac.usage == nil ? .headline : .largeTitle.weight(.light)).monospacedDigit()
                    if let used = app.mac.usage?.limits.max(by: { $0.used < $1.used }) {
                        ProgressTrack(progress: used.used, tint: used.used >= 0.8 ? Palette.warning : Palette.accent)
                        Text("\(used.title): \(Int((used.used * 100).rounded()))%").font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                .card()
            }
            .buttonStyle(.hapticPlain)
        } else {
            Button { router.push(.mac) } label: { ValueRow(title: tr("Uso de IA", "AI usage"), detail: tr("Ligue ao Mac para ver gastos e limites", "Link to your Mac to see spending and limits"), opens: true).card() }.buttonStyle(.hapticPlain)
        }
    }
}

struct UsageView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScreenScroll {
            if let usage = app.mac.usage {
                VStack(alignment: .leading, spacing: 2) {
                    Text(usage.month.formatted(.dateTime.month(.wide).year().locale(AppLanguage.locale))).font(.subheadline).foregroundStyle(Palette.muted)
                    Text(usage.total).font(.system(size: 48, weight: .thin)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    Text(UsageWords.answers(usage.answers) + " · " + tr("atualizado ", "updated ") + Clock.ago(usage.updatedAt, now: .now)).font(.footnote).foregroundStyle(Palette.muted)
                }
                if case .failed(let text) = app.mac.phase { Text(text).font(.footnote).foregroundStyle(Palette.muted) }
                if !usage.limits.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        CardTitle(title: tr("Limites dos planos", "Plan limits"))
                        ForEach(usage.limits) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack { Text(item.title).font(.subheadline); Spacer(); Text("\(Int((item.used * 100).rounded()))%").font(.subheadline).monospacedDigit() }
                                ProgressTrack(progress: item.used, tint: item.used >= 0.8 ? Palette.warning : Palette.accent)
                                if let reset = item.resetsAt { Text(tr("Volta ", "Resets ") + (Calendar.current.isDateInToday(reset) ? tr("às ", "at ") + Clock.time(reset) : "\(Clock.day(reset)), \(Clock.time(reset))")).font(.footnote).foregroundStyle(Palette.muted) }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .card()
                }
                VStack(alignment: .leading, spacing: 14) {
                    CardTitle(title: tr("Por projeto", "By project"))
                    ForEach(usage.groups) { group in
                        Button { router.push(.usageGroup(group.id)) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack { Text(UsageWords.name(group)).font(.subheadline); Spacer(); Text(group.value).font(.subheadline).monospacedDigit(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted) }
                                ProgressTrack(progress: group.part)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.hapticPlain)
                    }
                }
                .card()
                Text(tr("Valor de referência, pelo preço de tabela de cada modelo. Com assinatura (Claude Code, Codex) não é cobrança; com chave de API, quem cobra é o serviço.", "Reference value, at each model's list price. With a subscription (Claude Code, Codex) it isn't a charge; with an API key, the service bills you.")).font(.footnote).foregroundStyle(Palette.muted)
            } else {
                EmptyCard(title: tr("Ainda sem leitura", "No reading yet"), text: tr("Abra o HeyChomp no Mac, no mesmo Wi-Fi, e puxe esta tela para baixo.", "Open HeyChomp on your Mac, on the same Wi-Fi, and pull this screen down."))
            }
        }
        .navigationTitle(tr("Uso de IA", "AI usage")).navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.mac.sync() }
        .task { await app.mac.sync(force: false) }
    }
}

struct UsageGroupView: View {
    let id: String
    @Environment(AppModel.self) private var app
    @State private var byModel = false

    var body: some View {
        ScreenScroll {
            if let group = app.mac.usage?.groups.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.value).font(.system(size: 44, weight: .thin)).monospacedDigit()
                    Text(UsageWords.answers(group.answers)).font(.footnote).foregroundStyle(Palette.muted)
                    if let part = group.limitPart, let limit = group.limit {
                        ProgressTrack(progress: part, tint: part >= 0.8 ? Palette.warning : Palette.accent)
                        Text(tr("\(Int((part * 100).rounded()))% do limite de \(limit)", "\(Int((part * 100).rounded()))% of the \(limit) limit")).font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                if let most = group.days.max(), most > 0 {
                    VStack(alignment: .leading, spacing: 10) {
                        CardTitle(title: tr("Por dia", "By day"))
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(Array(group.days.enumerated()), id: \.offset) { _, value in
                                RoundedRectangle(cornerRadius: 2).fill(value > 0 ? Palette.accent : Palette.track).frame(maxWidth: .infinity).frame(height: value > 0 ? max(3, 56 * value / most) : 2)
                            }
                        }
                        .frame(height: 56, alignment: .bottom)
                        HStack { Text(tr("Dia 1", "Day 1")); Spacer(); Text(tr("Hoje", "Today")) }.font(.footnote).foregroundStyle(Palette.muted)
                    }
                    .card().accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Picker("", selection: $byModel) { Text(group.name.isEmpty ? tr("Por agente", "By agent") : tr("Por bot", "By bot")).tag(false); Text(tr("Por modelo", "By model")).tag(true) }.pickerStyle(.segmented)
                    let items = byModel ? group.models : group.bots
                    if items.isEmpty { Text(tr("Nada neste mês.", "Nothing this month.")).font(.subheadline).foregroundStyle(Palette.muted) }
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { Text(item.name).font(.subheadline).lineLimit(1); Spacer(); Text(item.value).font(.subheadline).monospacedDigit() }
                            ProgressTrack(progress: item.part)
                            Text(UsageWords.answers(item.answers) + (item.tokens > 0 ? " · " + item.tokens.formatted(.number.notation(.compactName).locale(AppLanguage.locale)) + " tokens" : "")).font(.footnote).foregroundStyle(Palette.muted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
                if !group.jobs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        CardTitle(title: tr("Últimos trabalhos", "Latest jobs"))
                        ForEach(group.jobs) { ValueRow(title: $0.title, detail: "\($0.who) · \(Clock.ago($0.date, now: .now))", value: $0.value).lineLimit(2) }
                    }
                    .card()
                }
            }
        }
        .navigationTitle(app.mac.usage?.groups.first { $0.id == id }.map(UsageWords.name) ?? "").navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.mac.sync() }
    }
}

enum UsageWords {
    static func name(_ group: MacUsage.Group) -> String { group.name.isEmpty ? tr("Equipe HeyChomp", "HeyChomp team") : group.name }
    static func answers(_ count: Int) -> String { count == 1 ? tr("1 resposta", "1 answer") : tr("\(count) respostas", "\(count) answers") }
}

private struct ScanSheet: View {
    let found: (String) -> Void
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        VStack(spacing: 16) {
            Text(tr("Aponte para o código na tela do Mac", "Point at the code on your Mac's screen")).font(.headline)
            switch access {
            case .authorized: CodeScanner(found: found).clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            case .notDetermined: ProgressView().frame(maxHeight: .infinity)
            default:
                Text(tr("Libere a Câmera em Ajustes do iPhone, HeyChomp.", "Allow the Camera in iPhone Settings, HeyChomp.")).font(.subheadline).foregroundStyle(Palette.muted).frame(maxHeight: .infinity)
                Button(tr("Abrir Ajustes", "Open Settings")) { openSettings() }.buttonStyle(.chompLargeNeutral)
            }
        }
        .padding(20).presentationDetents([.medium, .large]).presentationBackground(Palette.card)
        .task { if access == .notDetermined { access = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied } }
    }
}

/// A câmera do sistema lendo só QR. Nenhuma imagem é guardada.
private struct CodeScanner: UIViewRepresentable {
    let found: (String) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    @MainActor final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        nonisolated(unsafe) let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "heychomp.camera")
        private let found: (String) -> Void
        private var isDone = false

        init(found: @escaping (String) -> Void) { self.found = found }

        func start() {
            guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            queue.async { [session] in session.startRunning() }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }

        nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            MainActor.assumeIsolated {
                guard !isDone else { return }
                isDone = true
                found(text)
            }
        }
    }

    func makeCoordinator() -> Reader { Reader(found: found) }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        (view.layer as? AVCaptureVideoPreviewLayer)?.session = context.coordinator.session
        (view.layer as? AVCaptureVideoPreviewLayer)?.videoGravity = .resizeAspectFill
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}
    static func dismantleUIView(_ view: Preview, coordinator: Reader) { coordinator.stop() }
}
