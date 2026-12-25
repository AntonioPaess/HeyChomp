import SwiftUI

/// Ajustes do companheiro: onde ele fica na tela e como se comporta. Muda na hora.
struct CompanionPlacementSettings: View {
    @ObservedObject var preferences: CompanionPreferences
    @ObservedObject var notch: NotchWidgetViewModel
    @ObservedObject var activation: ActivationController
    private var en: Bool { activation.voiceLanguage.hasPrefix("en") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(en ? "Where Chomp lives on screen" : "Onde o Chomp fica na tela").font(.system(size: 20, weight: .light))
                Spacer()
                Text(en ? "changes right away" : "muda na hora, sem reiniciar").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 5), alignment: .leading, spacing: 10) {
                ForEach(CompanionPlacement.allCases) { place in card(place) }
            }
        }.companionCard()

        VStack(alignment: .leading, spacing: 14) {
            Text(en ? "Behavior" : "Comportamento").font(.system(size: 20, weight: .light))
            row(en ? "React when the pointer passes" : "Reagir quando o mouse passa", $preferences.hoverEnabled)
            row(en ? "Show up when an agent finishes or needs you" : "Aparecer quando um agente termina ou precisa de você", $preferences.surfacesEvents)
            row(en ? "Show the face of whoever is working" : "Mostrar o rosto de quem está trabalhando", $preferences.showsWorkingFaces)
            row(en ? "Hide in full screen and presentations" : "Esconder em tela cheia e apresentações", $preferences.hidesInFullScreen)
            Divider()
            HStack {
                Text(en ? "Live copilot in calls" : "Copiloto ao vivo em chamadas").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                Spacer()
                Text(en ? "coming soon" : "em breve").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            }
        }.companionCard()
    }

    private func row(_ title: String, _ value: Binding<Bool>) -> some View {
        VStack(spacing: 14) {
            Divider()
            HStack { Text(verbatim: title).font(.system(size: 13)); Spacer(minLength: 12); Toggle(title, isOn: value).labelsHidden().toggleStyle(WorkspaceSwitchStyle()) }
        }
    }

    private func card(_ place: CompanionPlacement) -> some View {
        let selected = notch.placement == place
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button { preferences.savedPlacement = place } label: {
            VStack(alignment: .leading, spacing: 6) {
                PlacementMiniature(place: place).frame(height: 88).padding(.bottom, 4)
                Text(place.title(en)).font(.system(size: 13, weight: .medium)).foregroundStyle(CompanionStyle.ink).lineLimit(1).minimumScaleFactor(0.85)
                Text(place.detail(en)).font(.system(size: 11.5)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.leading)
                    .lineLimit(3).frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            }
            .padding(10)
            .background(selected ? AnyShapeStyle(CompanionStyle.accent.opacity(0.07)) : AnyShapeStyle(Color.white.opacity(0.04)), in: shape)
            .overlay { shape.strokeBorder(selected ? CompanionStyle.accent : Color.white.opacity(0.10), lineWidth: 1) }
            .contentShape(shape)
        }.buttonStyle(.plain).focusEffectDisabled().accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// O desenho pequeno de cada lugar: uma tela preta e onde o Chomp aparece nela.
private struct PlacementMiniature: View {
    let place: CompanionPlacement
    var body: some View {
        ZStack {
            Color(white: 0.045)
            switch place {
            case .notch:
                HStack(spacing: 6) {
                    IslandEyes(width: 3, height: 5, animates: false)
                    RoundedRectangle(cornerRadius: 1.5).fill(CompanionStyle.accent).frame(width: 34, height: 3)
                }.padding(.horizontal, 12).frame(height: 16).background(Color.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7))
                    .overlay { UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5) }
                    .frame(maxHeight: .infinity, alignment: .top)
            case .bubble:
                face(30).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(9)
            case .cursor:
                HStack(alignment: .top, spacing: 2) {
                    Image(systemName: "cursorarrow").font(.system(size: 17)).foregroundStyle(.white)
                    face(22).padding(.top, 12)
                }
            case .side:
                VStack(spacing: 7) {
                    face(20); line(24); line(24); Spacer(minLength: 0)
                }.padding(.top, 9).frame(width: 42).frame(maxHeight: .infinity).background(Color.white.opacity(0.10)).frame(maxWidth: .infinity, alignment: .trailing)
            case .menuBar:
                VStack(alignment: .trailing, spacing: 3) {
                    HStack { Spacer(); IslandEyes(width: 2.5, height: 4, animates: false) }.padding(.horizontal, 10).frame(height: 11).background(Color.white.opacity(0.14))
                    VStack(alignment: .leading, spacing: 6) { line(44); line(32); line(38) }.padding(8).background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 6)).padding(.trailing, 6)
                    Spacer(minLength: 0)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1) }
        .accessibilityHidden(true)
    }
    private func face(_ size: CGFloat) -> some View {
        AgentPortrait(persona: .sig, size: size).background(Color.black, in: Circle()).overlay { Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75) }
    }
    private func line(_ width: CGFloat) -> some View { RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.32)).frame(width: width, height: 3) }
}
