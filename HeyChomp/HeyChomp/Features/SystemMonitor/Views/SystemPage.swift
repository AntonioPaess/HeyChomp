import SwiftUI

/// Sistema: o processador ao vivo, a memória e as leituras do Mac. O que o Mac não informa aparece como "sem leitura".
struct SystemPage: View {
    @ObservedObject var monitor: SystemMonitorViewModel
    let en: Bool
    @Environment(\.pageHeight) private var pageHeight
    @Environment(\.islandPreview) private var preview
    @State private var hovered: Int?
    @Environment(\.pageFit) private var fit
    private var reading: MonitorReading { monitor.reading }
    private var receivesUnknown: Bool { Self.receivesUnknown(reading.counters) }
    /// Este macOS pode informar só o que foi enviado; zero recebido com envio não é uma leitura.
    static func receivesUnknown(_ counters: SystemCounters) -> Bool { counters.received == 0 && counters.sent > 1_000_000 }

    var body: some View {
        VStack(spacing: PageGrid.gap) {
            if fit.widget {
                PageRow(height: 200) { processor.frame(height: 200); memory.frame(maxWidth: fit.column ? .infinity : 220).frame(height: 210) }
                figures
                PageRow { disks; details }
            } else {
                PageRow(height: max(230, PageGrid.body(pageHeight) - 296)) { processor; memory.frame(maxWidth: 260) }.cascade(1)
                figures.cascade(2)
                PageRow(height: 160) { disks; details }.cascade(3)
            }
        }.onAppear { if !preview { monitor.observe() } }.onDisappear { if !preview { monitor.stopObserving() } }
    }
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }

    private var processor: some View {
        let samples = monitor.history.enumerated().compactMap { index, item in item.cpu.map { (index: index, value: $0 * 100) } }
        return PageCard(title: en ? "Processor" : "Processador", spacing: 6) { Text(verbatim: en ? "last 2 minutes" : "últimos 2 minutos") } content: {
            big(hovered.flatMap { at in samples.indices.contains(at) ? samples.suffix(LoadMatrix.columns).map(\.value)[at] : nil }.map { "\(Int($0.rounded()))%" } ?? percent(reading.cpu))
            if samples.count > 1 {
                LoadMatrix(samples: samples.map(\.value), hovered: $hovered).frame(maxHeight: .infinity)
                    .accessibilityElement().accessibilityLabel(en ? "Processor use, last 2 minutes" : "Uso do processador, últimos 2 minutos").accessibilityValue(percent(reading.cpu) ?? none)
            } else {
                Text(en ? "Dots light up as readings arrive, every 2 seconds." : "Os pontos acendem conforme as leituras chegam, a cada 2 segundos.").foregroundStyle(CompanionStyle.muted).frame(maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
    }
    /// Quatro leituras numa faixa só, sem quatro cartões iguais.
    @ViewBuilder private var figures: some View {
        if fit.column {
            VStack(spacing: 0) {
                HStack(spacing: 0) { graphics; rule; network }.frame(height: 86)
                Rectangle().fill(CompanionStyle.edge.opacity(0.07)).frame(height: 1).padding(.horizontal, 16)
                HStack(spacing: 0) { battery; rule; power }.frame(height: 86)
            }.dashCard(radius: 18)
        } else { HStack(spacing: 0) { graphics; rule; network; rule; battery; rule; power }.frame(height: fit.widget ? 86 : 94).dashCard(radius: fit.widget ? 18 : 24) }
    }
    private var graphics: some View {
            tile(en ? "Graphics" : "Gráficos", value: percent(reading.gpu), note: reading.gpu == nil ? nil : "GPU")
    }
    private var network: some View {
            tile(en ? "Network" : "Rede", value: reading.download == nil || receivesUnknown ? nil : rate(reading.download), note: reading.upload.map { (en ? "sending " : "enviando ") + rate($0) })
    }
    private var battery: some View {
            tile(en ? "Battery" : "Bateria", value: percent(reading.battery), note: reading.battery == nil ? nil : reading.charging ? (en ? "charging" : "carregando") : reading.onAC ? (en ? "plugged in" : "na tomada") : (en ? "on battery" : "na bateria"))
    }
    private var power: some View {
            tile(en ? "Power" : "Energia", value: reading.watts.map { $0.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " W" }, note: reading.batteryHealth.map { (en ? "battery health " : "saúde da bateria ") + (percent($0) ?? "") })
    }
    private var rule: some View { Rectangle().fill(CompanionStyle.edge.opacity(0.07)).frame(width: 1).padding(.vertical, 18) }
    private var memory: some View {
        PageCard(title: en ? "Memory" : "Memória", spacing: 6) {
            if reading.memoryTotal > 0 {
                TickGauge(progress: Double(reading.memoryUsed) / Double(reading.memoryTotal)) {
                    Text(verbatim: gigabytes(reading.memoryUsed)).font(.system(size: 34, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: (en ? "of " : "de ") + gigabytes(reading.memoryTotal)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }.frame(maxHeight: .infinity)
            } else { big(nil); Spacer(minLength: 0) }
            fact(en ? "Pressure" : "Pressão", word(reading.memoryPressure))
            fact(en ? "Temperature" : "Temperatura", word(reading.thermalState))
        }
    }
    private var disks: some View {
        PageCard(title: en ? "Disks" : "Discos") {
            if reading.disks.isEmpty { Text(en ? "No disk readings yet." : "Ainda sem leituras de disco.").foregroundStyle(CompanionStyle.muted) }
            ForEach(reading.disks.prefix(3)) { disk in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: bytes(Double(disk.free))).font(.system(size: reading.disks.count == 1 ? 34 : 18, weight: .thin)).monospacedDigit()
                        Text(verbatim: (en ? "free of " : "livres de ") + bytes(Double(disk.total))).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                        Spacer(minLength: 8); Text(verbatim: disk.name).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                    }
                    SegmentBar(progress: Double(disk.total - disk.free) / Double(max(1, disk.total))).frame(height: reading.disks.count == 1 ? 18 : 8)
                }.frame(maxHeight: .infinity)
            }
        }
    }
    private var details: some View {
        PageCard(title: en ? "Details" : "Detalhes", spacing: 9) {
            fact(en ? "Received since startup" : "Recebido desde que ligou", receivesUnknown || reading.counters.received == 0 ? none : bytes(Double(reading.counters.received)))
            fact(en ? "Sent since startup" : "Enviado desde que ligou", reading.counters.sent == 0 ? none : bytes(Double(reading.counters.sent)))
            fact(en ? "Disk, reading and writing" : "Disco, lendo e gravando", reading.diskReadRate == nil ? none : rate(reading.diskReadRate) + " · " + rate(reading.diskWriteRate))
            fact(en ? "Local address" : "Endereço local", reading.localAddresses.first ?? none)
        }
    }
    private func tile(_ title: String, value: String?, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            Spacer(minLength: 0)
            Text(verbatim: value ?? none).font(.system(size: value == nil ? 17 : 28, weight: value == nil ? .light : .thin)).monospacedDigit().foregroundStyle(value == nil ? CompanionStyle.muted : CompanionStyle.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: note ?? " ").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.85)
        }.padding(.horizontal, fit.widget ? 14 : 20).padding(.vertical, fit.widget ? 12 : 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func big(_ value: String?) -> some View {
        Text(verbatim: value ?? none).font(.system(size: value == nil ? 22 : 46, weight: .thin)).monospacedDigit().foregroundStyle(value == nil ? CompanionStyle.muted : CompanionStyle.ink).lineLimit(1).minimumScaleFactor(0.6)
    }
    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(verbatim: name).foregroundStyle(CompanionStyle.muted).lineLimit(1); Spacer(minLength: 8); Text(verbatim: value).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8) }
    }
    private var none: String { en ? "No reading" : "Sem leitura" }
    private func word(_ raw: String) -> String { raw == "Unknown" ? none : NSLocalizedString(raw, comment: "") }
    private func percent(_ value: Double?) -> String? { value.map { "\(Int(($0 * 100).rounded()))%" } }
    private func gigabytes(_ value: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory) }
    private func bytes(_ value: Double) -> String { value < 1 ? "0 KB" : ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .decimal) }
    private func rate(_ value: Double?) -> String { value.map { bytes($0) + "/s" } ?? none }
}

/// O processador em matriz de pontos: cada coluna é uma leitura, a mais nova acesa em verde.
struct LoadMatrix: View {
    let samples: [Double]
    @Binding var hovered: Int?
    static let columns = 60
    var body: some View {
        GeometryReader { area in
            let pitch = area.size.width / CGFloat(Self.columns), rows = max(4, Int(area.size.height / pitch)), gap = max(1.5, pitch * 0.28)
            let shown = Array(samples.suffix(Self.columns)), first = Self.columns - shown.count, lit = hovered ?? shown.count - 1
            Canvas { context, size in
                for column in 0..<Self.columns {
                    let level = column < first ? 0 : max(1, Int((shown[column - first] / 100 * Double(rows)).rounded()))
                    for row in 0..<rows {
                        let box = CGRect(x: CGFloat(column) * pitch, y: size.height - CGFloat(row + 1) * pitch, width: pitch - gap, height: pitch - gap)
                        let color: Color = row >= level ? CompanionStyle.edge.opacity(0.06) : column - first == lit ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.42)
                        context.fill(Path(roundedRect: box, cornerRadius: pitch * 0.18), with: .color(color))
                    }
                }
            }.contentShape(Rectangle()).onContinuousHover { phase in
                if case .active(let point) = phase { let at = Int(point.x / pitch) - first; hovered = shown.indices.contains(at) ? at : nil } else { hovered = nil }
            }
        }
    }
}

/// Barra em blocos: quanto do disco está ocupado.
struct SegmentBar: View {
    let progress: Double
    var count = 32
    var body: some View {
        HStack(spacing: 3) { ForEach(0..<count, id: \.self) { index in RoundedRectangle(cornerRadius: 2).fill(CompanionStyle.edge.opacity(Double(index) + 0.5 < progress * Double(count) ? 0.8 : 0.1)) } }.accessibilityHidden(true)
    }
}

/// Medidor em meia-volta feito de riscos, com o número no centro.
struct TickGauge<Label: View>: View {
    let progress: Double
    @ViewBuilder var label: Label
    var body: some View {
        GeometryReader { area in
            let radius = min(area.size.width / 2, area.size.height - 6), center = CGPoint(x: area.size.width / 2, y: (area.size.height + radius) / 2)
            Canvas { context, _ in
                for tick in 0...44 {
                    let part = Double(tick) / 44, angle = Double.pi * (1 + part)
                    func at(_ r: CGFloat) -> CGPoint { CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)) }
                    context.stroke(Path { $0.move(to: at(radius - 14)); $0.addLine(to: at(radius - 2)) }, with: .color(CompanionStyle.edge.opacity(part <= progress ? 0.85 : 0.14)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }.accessibilityHidden(true)
            VStack(spacing: 0) { label }.frame(width: radius * 1.5).position(x: center.x, y: center.y - 28)
        }
    }
}
