import Collaboration
import SwiftUI

/// Foto e nome da conta em que a pessoa entrou neste Mac. Ficam só aqui.
enum MacAccount {
  @MainActor static let photo: NSImage? = CBUserIdentity(posixUID: getuid(), authority: .default())?.image
  static func firstName(_ full: String = NSFullUserName()) -> String {
    AboutPerson.clean(full.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "")
  }
}

/// A foto da pessoa; sem foto, as iniciais.
struct PersonPhoto: View {
  let name: String
  let size: CGFloat
  var photo: NSImage? = MacAccount.photo

  var body: some View {
    Group {
      if let photo { Image(nsImage: photo).resizable().scaledToFill() }
      else {
        Circle().fill(CompanionStyle.accent).overlay {
          Group {
            if let initials = PersonInitials.text(name) { Text(initials).font(.system(size: size * 0.34, weight: .semibold)) }
            else { Image(systemName: "person.fill").font(.system(size: size * 0.4)) }
          }.foregroundStyle(.black)
        }
      }
    }
    .frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
  }
}
