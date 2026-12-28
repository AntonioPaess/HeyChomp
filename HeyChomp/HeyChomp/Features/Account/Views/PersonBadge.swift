import SwiftUI

/// Nome da conta em que a pessoa entrou neste Mac.
enum MacAccount {
  static func firstName(_ full: String = NSFullUserName()) -> String {
    AboutPerson.clean(full.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "")
  }
}

/// As iniciais da pessoa. A Apple não dá aos apps a foto do iCloud.
struct PersonBadge: View {
  let name: String
  let size: CGFloat

  var body: some View {
    Circle().fill(CompanionStyle.accent).overlay {
      Group {
        if let initials = PersonInitials.text(name) { Text(initials).font(.system(size: size * 0.34, weight: .semibold)) }
        else { Image(systemName: "person.fill").font(.system(size: size * 0.4)) }
      }.foregroundStyle(CompanionStyle.accentOnFill)
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }
}
