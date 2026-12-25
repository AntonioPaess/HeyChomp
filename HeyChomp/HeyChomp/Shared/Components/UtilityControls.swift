import SwiftUI

struct UtilityMeter: View {
    var value: Double
    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(CompanionStyle.edge.opacity(0.12))
                .overlay(alignment: .leading) { Capsule().fill(CompanionStyle.accent).frame(width: geometry.size.width * min(1, max(0, value))) }
        }.frame(height: 5).accessibilityHidden(true)
    }
}
struct UtilityTabs<Choice: Hashable>: View {
    var choices: [Choice]
    @Binding var selection: Choice
    var title: (Choice) -> String
    var body: some View {
        PageChoices(values: choices, selection: $selection, columns: choices.count, height: 32) { NSLocalizedString(title($0), comment: "") }
    }

}

struct UtilityToggle: View {
    var title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack {
            Text(LocalizedStringKey(title)).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Toggle(LocalizedStringKey(title), isOn: $isOn).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
        }
    }
}
