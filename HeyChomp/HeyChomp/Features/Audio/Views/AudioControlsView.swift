import SwiftUI

private enum AudioPage: String, CaseIterable { case mixer = "Mixer", devices = "Devices", microphone = "Microphone" }
struct AudioControlsView: View {
    @EnvironmentObject private var audio: AudioViewModel
    @Environment(\.islandPreview) private var preview
    @State private var page: AudioPage = .mixer
    @State private var unmutedGains: [String: Float] = [:]
    var compact = false
    @Environment(\.pageFit) private var fit

    @EnvironmentObject private var activation: ActivationController
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }

    var body: some View {
        Group { if compact { island } else { workspace } }.foregroundStyle(CompanionStyle.ink)
            .onAppear { if !preview { audio.observe() } }
            .onDisappear { if !preview { audio.stopObserving() } }
    }

    /// A página: saída e microfone lado a lado, o volume por app e as preferências. Nada escondido em aba.
    private var workspace: some View {
        VStack(spacing: PageGrid.gap) {
            PageRow(height: 144) {
                device(en ? "Output" : "Saída", input: false, value: audio.state.outputVolume) { EmptyView() }
                device(en ? "Microphone" : "Microfone", input: true, value: audio.state.inputVolume) {
                    if let muted = audio.state.inputMuted {
                        Button(LocalizedStringKey(muted ? "Unmute microphone" : "Mute microphone")) { audio.muteInput(!muted) }.buttonStyle(IslandActionStyle(primary: muted))
                    }
                }
            }.cascade(1)
            PageRow(height: 172) { apps; shortcuts }.cascade(2)
            preferred.cascade(3)
            if let error = audio.error { Text(error).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private func device<A: View>(_ title: String, input: Bool, value: Float?, @ViewBuilder action: () -> A) -> some View {
        let found = (input ? audio.state.input : audio.state.output) != 0
        return PageCard(title: title, spacing: 6) { if found { deviceMenu(input: input) } } content: {
            HStack(alignment: .lastTextBaseline) {
                Text(verbatim: value.map { "\(Int(($0 * 100).rounded()))%" } ?? (!found ? (en ? "None connected" : "Nenhum aparelho") : en ? "Fixed volume" : "Volume fixo")).font(.system(size: value == nil ? 22 : 46, weight: .thin)).monospacedDigit().foregroundStyle(value == nil ? CompanionStyle.muted : CompanionStyle.ink)
                Spacer(minLength: 8)
                action()
            }.frame(height: 56)
            Spacer(minLength: 0)
            if let value {
                HorizontalAudioSlider(value: value) { audio.setVolume($0, input: input) }.accessibilityLabel(title)
            } else if found {
                Text(verbatim: input ? (en ? "This microphone has no volume control on the Mac." : "Este microfone não tem controle de volume no Mac.") : (en ? "This device sets its own volume." : "Este aparelho controla o próprio volume.")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
        }
    }
    private var apps: some View {
        PageCard(title: en ? "Volume by app" : "Volume por app") {
            if audio.access == .requesting { ProgressView().controlSize(.small) }
            else if audio.perAppEnabled { Button(en ? "Turn off" : "Desligar") { audio.disableApplications() }.buttonStyle(IslandActionStyle()) }
        } content: {
            if audio.visibleApps.isEmpty || !audio.perAppEnabled {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: audio.perAppEnabled ? (en ? "Nothing is playing now." : "Nada tocando agora.") : (en ? "Turn down one app without touching the others." : "Abaixe um app sem mexer nos outros.")).font(.system(size: 17, weight: .light))
                        Text(verbatim: audio.perAppEnabled ? (en ? "Apps show up here when they play sound on this output." : "Os apps aparecem aqui quando tocarem som nesta saída.") : (en ? "macOS asks for system audio access. The sound stays on your Mac and is never saved." : "O macOS pede acesso ao áudio do sistema. O som fica no seu Mac e nunca é gravado.")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if !audio.perAppEnabled { HStack(spacing: 8) {
                        if audio.access == .permissionRequired || audio.access == .failed { Button("Audio permission") { audio.openAudioPermissionSettings() }.buttonStyle(IslandActionStyle(height: 34)) }
                        Button(audio.access == .off ? (en ? "Turn on" : "Ligar") : (en ? "Try again" : "Tentar de novo")) { Task { await audio.enableApplications() } }.buttonStyle(IslandActionStyle(primary: true, height: 34)).disabled(audio.access == .requesting)
                    } }
                }.frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 6) { ForEach(audio.visibleApps) { app in appRow(app) } }
            }
            if !audio.hiddenApps.isEmpty {
                Menu(en ? "\(audio.hiddenApps.count) hidden" : "\(audio.hiddenApps.count) escondidos") { ForEach(audio.hiddenApps) { app in Button(en ? "Show \(app.name)" : "Mostrar \(app.name)") { audio.restoreApp(app.id) } } }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12))
            }
        }
    }
    private func appRow(_ app: AudioApplicationInfo) -> some View {
        let gain = audio.routedApps.contains(app.id) ? audio.gains[app.id] ?? 1 : 1, live = !app.processes.isEmpty
        return HStack(spacing: fit.slim ? 8 : 14) {
            if let icon = AudioAppIdentity.icon(for: app) { Image(nsImage: icon).resizable().scaledToFit().frame(width: 26, height: 26) } else { Image(systemName: "waveform").frame(width: 26) }
            Text(verbatim: app.name).lineLimit(1).frame(width: fit.slim ? 58 : 84, alignment: .leading)
            HorizontalAudioSlider(value: gain, enabled: live) { audio.setGain($0, app: app) }.accessibilityLabel(app.name)
            Text(verbatim: live ? "\(Int((gain * 100).rounded()))%" : (en ? "quiet" : "em silêncio")).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.7).frame(width: fit.slim ? 40 : 66, alignment: .trailing)
            Button { if gain > 0 { unmutedGains[app.id] = gain; audio.setGain(0, app: app) } else { audio.setGain(unmutedGains[app.id] ?? 1, app: app) } } label: { Image(systemName: gain == 0 ? "speaker.slash" : "speaker.wave.2").frame(width: 28, height: 28).contentShape(Rectangle()) }
                .buttonStyle(.plain).disabled(!live).accessibilityLabel(gain == 0 ? "Unmute \(app.name)" : "Mute \(app.name)")
            Menu {
                Button(audio.favoriteApps.contains(app.id) ? (en ? "Remove favorite" : "Tirar dos favoritos") : (en ? "Favorite" : "Favoritar")) { audio.toggleFavorite(app) }
                Button(en ? "Hide from this list" : "Esconder da lista") { audio.hideApp(app) }
            } label: { Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("\(app.name) mixer options")
        }.frame(height: 38)
    }
    private var preferred: some View {
        PageCard(title: en ? "Preferred devices" : "Aparelhos preferidos") {
            PageToggle(title: en ? "Switch by itself when one connects" : "Trocar sozinho quando um conectar", detail: en ? "Your choice stays until something connects or disconnects." : "A sua escolha vale até algo conectar ou desconectar.", isOn: $audio.automaticDevices)
            if audio.state.devices.isEmpty { Text(en ? "No devices found." : "Nenhum aparelho encontrado.").foregroundStyle(CompanionStyle.muted) }
            else { (fit.column ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 24))) { priorityList(input: false); priorityList(input: true) } }
        }
    }
    private var shortcuts: some View {
        PageCard(title: en ? "Shortcuts" : "Atalhos", spacing: 18) {
            PageSetting(title: en ? "Switch output" : "Trocar a saída", detail: NSLocalizedString(activation.audioShortcutStatuses[.nextOutput] ?? "Shortcut off", comment: "")) { ShortcutRecorder(action: .nextOutput) }
            PageSetting(title: en ? "Mute the microphone" : "Silenciar o microfone", detail: NSLocalizedString(activation.audioShortcutStatuses[.muteMicrophone] ?? "Shortcut off", comment: "")) { ShortcutRecorder(action: .muteMicrophone) }
        }
    }

    private var island: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 20) {
            ViewThatFits(in: .horizontal) {
                HStack { deviceMenu(input: false); Spacer(); audioTabs }
                VStack(alignment: .leading, spacing: 8) { deviceMenu(input: false); audioTabs }
            }
            switch page {
            case .mixer: mixer
            case .devices:
                VStack(alignment: .leading, spacing: 18) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            ToolGroup(title: "Output", detail: "Changes the Mac's default audio device.") { deviceMenu(input: false) }
                            ToolGroup(title: "Input") { deviceMenu(input: true) }
                        }
                        VStack(spacing: 16) {
                            ToolGroup(title: "Output", detail: "Changes the Mac's default audio device.") { deviceMenu(input: false) }
                            ToolGroup(title: "Input") { deviceMenu(input: true) }
                        }
                    }
                    ToolGroup(title: "Preferred devices") {
                        ToolToggleRow(title: "Use preferred devices when they connect",
                                      status: "Your manual choice stays until devices connect or disconnect. Preferences use device identity, including AirPods.",
                                      isOn: $audio.automaticDevices)
                        priorityList(input: false)
                        priorityList(input: true)
                    }
                }.frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            case .microphone:
                HStack(spacing: 30) {
                    volumeColumn("Input", symbol: "mic", value: audio.state.inputVolume, height: compact ? 80 : 160) { audio.setVolume($0, input: true) }
                    VStack(alignment: .leading, spacing: 16) {
                        deviceMenu(input: true)
                        if let muted = audio.state.inputMuted {
                            Button(LocalizedStringKey(muted ? "Unmute microphone" : "Mute microphone")) { audio.muteInput(!muted) }.buttonStyle(CompanionButtonStyle(primary: muted))
                        } else { Text("This device doesn't provide a hardware mute control.").font(.caption).foregroundStyle(CompanionStyle.muted) }
                        Text("No microphone recording. These are device controls.").font(.caption).foregroundStyle(CompanionStyle.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let error = audio.error { Text(error).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).lineLimit(3).help(error) }
        }
    }
    private var audioTabs: some View {
        UtilityTabs(choices: AudioPage.allCases, selection: $page, title: { $0.rawValue })
    }
    private var mixer: some View {
        VStack(alignment: .leading, spacing: 14) {
            if audio.visibleApps.isEmpty { quietMixer } else {
            HStack(alignment: .top, spacing: compact ? 14 : 24) {
                volumeColumn("Master", symbol: "speaker.wave.2", value: audio.state.outputVolume, height: compact ? 80 : 160) { audio.setVolume($0) }
                Rectangle().fill(CompanionStyle.edge.opacity(0.1)).frame(width: 1, height: compact ? 145 : 225)
                Group {
                    if preview { GeometryReader { geometry in applicationColumns.frame(width: geometry.size.width, alignment: .leading).clipped() } }
                    else { ScrollView(.horizontal) { applicationColumns }.scrollIndicators(.hidden) }
                }.frame(maxWidth: .infinity, alignment: .leading).frame(height: compact ? 176 : 255)

            }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Button(LocalizedStringKey(audio.access == .requesting ? "Requesting access…" : audio.perAppEnabled ? "Turn off app mixer" : audio.access == .off ? "Enable app mixer" : "Retry app mixer")) {
                        if audio.perAppEnabled { audio.disableApplications() }
                        else { Task { await audio.enableApplications() } }
                    }.buttonStyle(CompanionButtonStyle(primary: !audio.perAppEnabled, compact: compact)).disabled(audio.access == .requesting)
                    if audio.access == .requesting { ProgressView().controlSize(.small) }
                    if !audio.hiddenApps.isEmpty {
                        Menu {
                            ForEach(audio.hiddenApps) { app in
                                Button("Show \(app.name)") { audio.restoreApp(app.id) }
                            }
                        } label: { Label("Hidden apps", systemImage: "eye.slash") }
                            .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize().font(.caption)
                            .help("Show hidden audio apps").accessibilityLabel("Show hidden audio apps")
                    }
                    if audio.access == .permissionRequired || audio.access == .failed || audio.perAppEnabled {
                        Button("Audio permission") { audio.openAudioPermissionSettings() }.buttonStyle(.plain).font(.caption)
                    }
                }
                Text(LocalizedStringKey(audio.perAppEnabled ? "Adjust an app below 100% to mix it on this output." : "Allow system audio in the macOS prompt. Audio stays local and isn't saved."))
                    .font(.caption2).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    /// Nothing is playing: one row for the master volume and one line saying where apps will show.
    private var quietMixer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "speaker.wave.2").font(.system(size: 15, weight: .medium)).frame(width: 22)
                Text("Master").font(.callout.weight(.medium)).fixedSize()
                HorizontalAudioSlider(value: audio.state.outputVolume ?? 0, enabled: audio.state.outputVolume != nil) { audio.setVolume($0) }
                    .accessibilityLabel("Master volume")
                Text(LocalizedStringKey(audio.state.outputVolume.map { "\(Int($0 * 100))%" } ?? "Fixed")).font(.caption.weight(.medium)).monospacedDigit()
                    .foregroundStyle(CompanionStyle.muted).frame(width: 44, alignment: .trailing)
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(CompanionStyle.edge.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 12) {
                Image(systemName: "waveform").font(.system(size: 15, weight: .medium)).foregroundStyle(CompanionStyle.wash(.toni)).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(audio.hiddenApps.isEmpty ? "Your audio apps appear here." : "No apps shown.").font(.callout.weight(.semibold))
                    Text(audio.hiddenApps.isEmpty ? "Play audio on this output to adjust an app separately." : "Use Hidden apps to restore one to the mixer.").font(.caption).foregroundStyle(CompanionStyle.muted)
                }
            }.padding(.horizontal, 14)
        }
    }
    private var applicationColumns: some View {
        HStack(alignment: .top, spacing: compact ? 18 : 26) {
            if audio.visibleApps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(audio.hiddenApps.isEmpty ? "Your audio apps appear here." : "No apps shown.").font(.headline)
                    Text(audio.hiddenApps.isEmpty ? "Play audio on this output to adjust an app separately." : "Use Hidden apps to restore one to the mixer.").font(.caption).foregroundStyle(CompanionStyle.muted)
                }.frame(minWidth: compact ? 200 : 210, minHeight: compact ? 130 : 185, alignment: .center)
            }
            ForEach(audio.visibleApps) { app in
                VStack(spacing: 12) {
                    HStack(spacing: 5) {
                        if let icon = AudioAppIdentity.icon(for: app) { Image(nsImage: icon).resizable().scaledToFit().frame(width: 25, height: 25) }
                        else { Image(systemName: "waveform").font(.system(size: 24)).frame(height: 25) }
                        Menu {
                            Button(audio.favoriteApps.contains(app.id) ? "Remove favorite" : "Favorite") { audio.toggleFavorite(app) }
                            Button("Move left") { audio.moveApp(app, direction: -1) }.disabled(!audio.canMoveApp(app, direction: -1))
                            Button("Move right") { audio.moveApp(app, direction: 1) }.disabled(!audio.canMoveApp(app, direction: 1))
                            Divider()
                            Button("Hide from mixer") { audio.hideApp(app) }
                                .help("Hidden apps play at their normal volume. Your saved mixer volume returns when you show the app again.")
                        } label: { Image(systemName: audio.favoriteApps.contains(app.id) ? "star.fill" : "ellipsis").font(.caption2) }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("\(app.name) mixer options")
                    }
                    let gain = audio.routedApps.contains(app.id) ? audio.gains[app.id] ?? 1 : 1
                    VerticalAudioSlider(value: gain, height: compact ? 80 : 160, enabled: audio.perAppEnabled && !app.processes.isEmpty) { audio.setGain($0, app: app) }
                        .accessibilityLabel("\(app.name) volume")
                    HStack(spacing: 6) {
                        Text(LocalizedStringKey(app.processes.isEmpty ? "Waiting" : "\(Int(gain * 100))%")).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        Button {
                            if gain > 0 { unmutedGains[app.id] = gain; audio.setGain(0, app: app) }
                            else { audio.setGain(unmutedGains[app.id] ?? 1, app: app) }
                        } label: { Image(systemName: gain == 0 ? "speaker.slash" : "speaker.wave.2") }.buttonStyle(.plain).disabled(!audio.perAppEnabled || app.processes.isEmpty).accessibilityLabel(gain == 0 ? "Unmute \(app.name)" : "Mute \(app.name)")
                    }.foregroundStyle(CompanionStyle.muted)
                    Text(app.name).font(.caption2).foregroundStyle(app.processes.isEmpty ? CompanionStyle.muted : CompanionStyle.ink).lineLimit(1).frame(width: compact ? 62 : 85).help(app.name + (app.isPlaying ? " · Playing" : app.processes.isEmpty ? " · Play audio to connect" : " · Connected, currently silent"))
                }.frame(width: compact ? 62 : 85)
            }
        }.padding(.horizontal, 2)
    }
    private func volumeColumn(_ title: String, symbol: String, value: Float?, height: CGFloat, action: @escaping (Float) -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 23)).frame(height: 25)
            VerticalAudioSlider(value: value ?? 0, height: height, enabled: value != nil, onChange: action).accessibilityLabel("\(title) volume")
            Text(LocalizedStringKey(value.map { "\(Int($0 * 100))%" } ?? "Fixed")).font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
            Text(LocalizedStringKey(title)).font(.caption2)
        }.frame(width: compact ? 48 : 65)
    }
    private func deviceMenu(input: Bool) -> some View {
        let id = input ? audio.state.input : audio.state.output
        let current = audio.state.devices.first(where: { $0.id == id })
        let name = current.map { Text($0.name) } ?? Text(LocalizedStringKey(input ? "No input device" : "No output device"))
        return Group {
            if preview { Label { name + Text(" ⌄") } icon: { Image(systemName: current?.symbol ?? "speaker.wave.2") }.font(.callout.weight(.semibold)).lineLimit(1) }
            else {
                Menu {
                    ForEach(audio.state.devices.filter { input ? $0.inputChannels > 0 : $0.outputChannels > 0 }) { device in
                        Button { audio.selectDevice(device.id, input: input) } label: { Label(device.name + (device.id == id ? " ✓" : ""), systemImage: device.symbol) }
                    }
                } label: { Label { name } icon: { Image(systemName: current?.symbol ?? "speaker.wave.2") }.font(.callout.weight(.semibold)).lineLimit(1) }.menuStyle(.borderlessButton).accessibilityLabel(input ? "Input device" : "Output device").accessibilityValue(name)
            }
        }
    }
    private func priorityList(input: Bool) -> some View {
        let priority = input ? audio.inputPriority : audio.outputPriority
        let devices = audio.state.devices.filter { (input ? $0.inputChannels : $0.outputChannels) > 0 }.sorted { (priority.firstIndex(of: $0.uid) ?? 999) < (priority.firstIndex(of: $1.uid) ?? 999) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: input ? (en ? "Microphones, in order" : "Microfones, em ordem") : (en ? "Outputs, in order" : "Saídas, em ordem")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            ForEach(devices) { device in
                HStack {
                    Label(device.name, systemImage: device.symbol).font(.system(size: 13)).lineLimit(1)
                    Spacer()
                    if let rank = priority.firstIndex(of: device.uid) { Text("\(rank + 1)").font(.caption).foregroundStyle(CompanionStyle.accentInk) }
                    Menu {
                        Button(en ? "Prefer or move up" : "Preferir ou subir") { audio.preferDevice(device, input: input) }
                        Button(en ? "Move down" : "Descer") { audio.preferDevice(device, input: input, direction: 1) }
                        Button(en ? "Remove preference" : "Tirar da lista") { audio.removePriority(device, input: input) }.disabled(!priority.contains(device.uid))
                    } label: { Image(systemName: "ellipsis").frame(width: 28, height: 20).contentShape(Rectangle()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(en ? "\(device.name), order" : "\(device.name), ordem")
                }
            }
        }
    }
}
struct HorizontalAudioSlider: View {
    let value: Float
    var enabled = true
    var onChange: (Float) -> Void
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(CompanionStyle.edge.opacity(0.12))
                Capsule().fill(enabled ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.18)).frame(width: max(8, geometry.size.width * CGFloat(value)))
            }
            .frame(height: 8).frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in if enabled { onChange(Float(min(1, max(0, event.location.x / max(1, geometry.size.width))))) } })
        }
        .frame(height: 24)
        // A light tap on Force Touch trackpads when the level reaches 0% or 100%.
        .sensoryFeedback(.levelChange, trigger: value <= 0 || value >= 1) { _, edge in edge }
        .accessibilityElement(children: .ignore).accessibilityValue(enabled ? "\(Int(value * 100)) percent" : "Unavailable")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction { case .increment: onChange(min(1, value + 0.05)); case .decrement: onChange(max(0, value - 0.05)); @unknown default: break }
        }
    }
}
struct VerticalAudioSlider: View {
    let value: Float
    let height: CGFloat
    var enabled = true
    var onChange: (Float) -> Void
    var body: some View {
        Capsule().fill(CompanionStyle.edge.opacity(0.12))
            .overlay(alignment: .bottom) { Rectangle().fill(enabled ? CompanionStyle.edge.opacity(0.95) : CompanionStyle.edge.opacity(0.18)).frame(height: height * CGFloat(value)) }
            .frame(width: 36, height: height).clipShape(Capsule()).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in if enabled { onChange(Float(min(1, max(0, 1 - event.location.y / height)))) } })
            .sensoryFeedback(.levelChange, trigger: value <= 0 || value >= 1) { _, edge in edge }
            .accessibilityElement(children: .ignore).accessibilityValue(enabled ? "\(Int(value * 100)) percent" : "Unavailable")
            .accessibilityAdjustableAction { direction in
                guard enabled else { return }
                switch direction { case .increment: onChange(min(1, value + 0.05)); case .decrement: onChange(max(0, value - 0.05)); @unknown default: break }
            }
    }
}
