import SwiftUI

// The editor only changes saved layout preferences. Its miniature never starts
// a timer, opens a window or invokes the actions pictured inside the island.
struct IslandLayoutEditor: View {
    @StateObject private var viewModel = IslandLayoutEditorViewModel()
    @ObservedObject var preferences: CompanionPreferences
    @EnvironmentObject private var notch: NotchWidgetViewModel
    @EnvironmentObject private var activation: ActivationController
    var onPreview: () -> Void
    @Environment(\.islandPreview) private var staticPreview
    @Environment(\.workspaceGlass) private var workspace
    @State private var editingTool: Int?
    @State private var dropTool: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !workspace {
            VStack(alignment: .leading, spacing: 8) {
                Text("Dynamic Island").font(.system(size: 29, weight: .light))
                Text("Your companion, controls and everyday tools, together at the top of your screen.")
                    .foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            }
            CompanionPlacementSettings(preferences: preferences, notch: notch, activation: activation)

            HStack(spacing: 10) {
                if staticPreview { layoutLabel }
                else {
                    Menu {
                        ForEach(IslandRailPreset.allCases) { preset in
                            Button { preferences.applyRailPreset(preset) } label: {
                                Label(preset.rawValue, systemImage: preferences.railActions == preset.actions ? "checkmark" : "circle")
                            }
                        }
                    } label: { layoutLabel }
                    .menuStyle(.borderlessButton).fixedSize().focusEffectDisabled()
                    .accessibilityLabel("Layout presets")
                }
                Button(action: onPreview) {
                    Image(systemName: "arrow.up.right.square").font(.system(size: 16))
                        .frame(width: 42, height: 34)
                        .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain).focusEffectDisabled().help("Open the island preview")
                    .accessibilityLabel("Open the island preview")
                Spacer()
                Text("Changes save automatically").font(.caption).foregroundStyle(CompanionStyle.muted)
            }

            canvas

            Text("Click + to add a button. Drag buttons to change their order. Click a button to change or remove it.")
                .font(.callout).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)

            toolEditor

            VStack(alignment: .leading, spacing: 16) {
                Text("Size").font(.headline)
                HStack(spacing: 12) {
                    ForEach(WidgetSize.allCases) { size in
                        sizeCard(size)
                    }
                }
                Text("Expanded panels use this size. The compact island keeps the camera’s physical height.")
                    .font(.caption).foregroundStyle(CompanionStyle.muted)
            }.companionCard()

            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(CompanionStyle.accentInk)
                    .frame(width: 38, height: 38).background(CompanionStyle.edge.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Liquid Glass").font(.callout.weight(.semibold))
                    Text("Optional translucent island panels.").font(.caption).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
                Toggle("Liquid Glass in Dynamic Island", isOn: $preferences.islandGlass)
                    .labelsHidden().toggleStyle(WorkspaceSwitchStyle())
            }.companionCard()
        }
    }

    private var layoutLabel: some View {
        HStack(spacing: 40) {
            Text("Layout").font(.callout.weight(.medium))
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
        }.padding(.horizontal, 14).frame(height: 34)
            .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }

    private var toolEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your tools").font(.headline)
                    Text("Choose the ten tiles shown in the island menu. Click to replace; drag to rearrange.")
                        .font(.caption).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
                Button("Reset tools") { preferences.resetTools() }
                    .buttonStyle(.plain).foregroundStyle(CompanionStyle.accentInk)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(0..<10) { slot in toolEditorSlot(slot) }
            }
        }.companionCard()
    }

    @ViewBuilder private func toolEditorSlot(_ slot: Int) -> some View {
        let action = preferences.toolActions[slot]
        let tile = Button { editingTool = slot } label: {
            VStack(spacing: 7) {
                Image(systemName: action.symbol).font(.system(size: 20)).frame(height: 24)
                Text(LocalizedStringKey(action.rawValue)).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(CompanionStyle.ink)
            .frame(maxWidth: .infinity).frame(height: 70)
            .background(CompanionStyle.edge.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(dropTool == slot ? CompanionStyle.accent : .clear, lineWidth: 2) }
        }
        .buttonStyle(.plain).focusEffectDisabled()
        .accessibilityLabel("Tool \(slot + 1): \(action.rawValue)")
        .popover(isPresented: Binding(get: { editingTool == slot }, set: { if !$0 { editingTool = nil } })) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tool \(slot + 1)").font(.headline).padding(8)
                ForEach(IslandToolAction.allCases) { option in
                    Button {
                        preferences.setTool(option, at: slot)
                        editingTool = nil
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.symbol).frame(width: 20)
                            Text(LocalizedStringKey(option.rawValue))
                            Spacer()
                            if option == action { Image(systemName: "checkmark") }
                        }.padding(8).contentShape(Rectangle())
                    }.buttonStyle(.plain).focusEffectDisabled()
                }
            }.padding(10).frame(width: 220)
        }
        if staticPreview { tile }
        else {
            tile.draggable("sieghart.tool.\(slot)")
                .dropDestination(for: String.self) { items, _ in
                    guard let value = items.first, items.count == 1, value.hasPrefix("sieghart.tool."),
                          let source = Int(value.dropFirst("sieghart.tool.".count)), (0..<10).contains(source) else { return false }
                    preferences.moveTool(from: source, to: slot)
                    dropTool = nil
                    return true
                } isTargeted: { targeted in
                    if targeted, dropTool != slot { IslandHaptics.shared.play(.alignment) }
                    dropTool = targeted ? slot : nil
                }
        }
    }

    /// O painel em miniatura com os quatro atalhos embaixo, exatamente onde eles aparecem.
    private var canvas: some View {
        VStack(spacing: 14) {
            IslandLayoutMiniature().frame(height: 120).allowsHitTesting(false).accessibilityHidden(true)
            HStack(spacing: 8) { ForEach(preferences.railSlots, id: \.self) { slot in slotControl(slot) } }
        }
        .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 18).frame(maxWidth: 480)
        .background(Color.black, in: NotchPanelShape())
        .overlay { NotchPanelShape().stroke(Color.white.opacity(0.14), lineWidth: 1) }
        .frame(maxWidth: .infinity).padding(.bottom, 24)
        .background(CompanionStyle.edge.opacity(0.055), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func slotControl(_ slot: Int) -> some View {
        let saved = preferences.railActions[slot], action = saved.isParked ? .none : saved
        // Native drag/drop hosting is absent in an ImageRenderer. Draw the
        // same control directly for offscreen previews; runtime keeps it live.
        if staticPreview { IslandEditorSlot(action: action, active: false, edit: {}) }
        else if action == .none { slotButton(slot, action: action) }
        else { slotButton(slot, action: action).draggable("sieghart.rail.\(slot)") }
    }

    private func slotButton(_ slot: Int, action: IslandRailAction) -> some View {
        IslandEditorSlot(action: action, active: viewModel.editingSlot == slot || viewModel.dropSlot == slot) { viewModel.editingSlot = slot }
            .accessibilityLabel("\(positionLabel(slot)): \(action == .none ? "Add button" : action.rawValue)")
            .accessibilityHint("Click to edit. Drag a button here to move it.")
            .popover(isPresented: Binding(get: { viewModel.editingSlot == slot }, set: { if !$0 { viewModel.editingSlot = nil } }), arrowEdge: .bottom) {
                actionPicker(slot)
            }
            .dropDestination(for: String.self) { items, _ in
                guard items.count == 1, let value = items.first, value.hasPrefix("sieghart.rail."),
                      let source = Int(value.dropFirst("sieghart.rail.".count)), (0..<6).contains(source), source != slot,
                      preferences.railActions[source] != .none else { return false }
                preferences.moveRail(from: source, to: slot); viewModel.editingSlot = nil; viewModel.dropSlot = nil; return true
            } isTargeted: { targeted in
                if targeted, viewModel.dropSlot != slot { IslandHaptics.shared.play(.alignment) }
                if targeted { viewModel.dropSlot = slot }
                else if viewModel.dropSlot == slot { viewModel.dropSlot = nil }
            }
    }

    private func actionPicker(_ slot: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(positionLabel(slot)).font(.headline).padding(.horizontal, 10).padding(.vertical, 8)
            ForEach(IslandRailAction.allCases.filter { $0 != .none && !$0.isParked }) { action in
                Button {
                    preferences.editRail(action, at: slot); viewModel.editingSlot = nil
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: action.symbol).frame(width: 20).foregroundStyle(CompanionStyle.accentInk)
                        Text(LocalizedStringKey(action.rawValue))
                        Spacer()
                        if preferences.railActions[slot] == action { Image(systemName: "checkmark").foregroundStyle(CompanionStyle.accentInk) }
                    }.padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.plain).focusEffectDisabled()
            }
            if preferences.railActions[slot] != .none, !preferences.railActions[slot].isParked {
                Divider().padding(.vertical, 4)
                Button {
                    preferences.editRail(.none, at: slot); viewModel.editingSlot = nil
                } label: { Label("Remove button", systemImage: "minus.circle").padding(10) }
                    .buttonStyle(.plain).focusEffectDisabled()
            }
        }.padding(10).frame(width: 230)
    }

    private func sizeCard(_ size: WidgetSize) -> some View {
        let selected = preferences.widgetSize == size
        return Button { preferences.widgetSize = size } label: {
            VStack(spacing: 14) {
                Image(systemName: size == .small ? "arrow.down.and.line.horizontal.and.arrow.up" : size == .large ? "arrow.up.left.and.arrow.down.right" : "arrow.left.and.right")
                    .font(.system(size: 25, weight: .medium)).frame(height: 32)
                Text(LocalizedStringKey(size.rawValue)).font(.callout.weight(.semibold))
            }.foregroundStyle(selected ? CompanionStyle.accentInk : CompanionStyle.muted)
                .frame(maxWidth: .infinity).frame(height: 106)
                .background(CompanionStyle.edge.opacity(selected ? 0.09 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? CompanionStyle.accent.opacity(0.8) : .clear, lineWidth: 1.5) }
        }.buttonStyle(.plain).focusEffectDisabled().accessibilityLabel("\(size.rawValue) widget")
            .accessibilityValue(selected ? "Selected" : "")
    }

    private func positionLabel(_ slot: Int) -> String {
        String(format: NSLocalizedString("Button %d", comment: "Quick button position"), (preferences.railSlots.firstIndex(of: slot) ?? slot) + 1)
    }
}

private struct IslandEditorSlot: View {
    var action: IslandRailAction
    var active: Bool
    var edit: () -> Void
    @State private var hovering = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Button(action: edit) {
            Image(systemName: action == .none ? "plus" : action.symbol).font(.system(size: 15, weight: .regular))
                .foregroundStyle(action == .none ? CompanionStyle.muted : CompanionStyle.ink)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(Color.white.opacity(action == .none ? 0 : 0.08), in: shape)
                .overlay {
                    if active || hovering { shape.strokeBorder(CompanionStyle.accent, lineWidth: 1.5) }
                    else if action == .none { shape.strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
                }.contentShape(shape)
        }.buttonStyle(.plain).focusEffectDisabled().onHover { hovering = $0 }
            .help(action == .none ? "Add button" : "Edit \(action.rawValue)")
    }
}

private struct IslandLayoutMiniature: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                AgentPortrait(persona: .sig, size: 22)
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.22)).frame(width: 130, height: 4)
                Spacer()
            }.padding(.horizontal, 10).frame(height: 36).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack(spacing: 14) {
                AgentPortrait(persona: .sig, size: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ready when you are.").font(.system(size: 16, weight: .light))
                    Text("Your shortcuts sit right below.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
            }
        }.foregroundStyle(.white)
    }
}
