import Foundation

/// The two legal texts the app links to. This file is compiled by the Mac and the iPhone
/// projects, so each address lives in one place.
///
/// The text is written by the owner and reviewed by a lawyer; the app never ships a draft.
/// Until an address is filled in, the row says the document is not published and is not a button.
enum LegalDocument: String, CaseIterable, Identifiable, Sendable {
    case privacy, terms

    var id: String { rawValue }

    /// The public page, the same one given to the App Store. Fill in when published.
    private var address: String {
        switch self {
        case .privacy: ""
        case .terms: ""
        }
    }

    var url: URL? { Self.publicPage(address) }

    func title(english: Bool) -> String {
        switch self {
        case .privacy: english ? "Privacy Policy" : "Política de privacidade"
        case .terms: english ? "Terms of Use" : "Termos de uso"
        }
    }

    /// Accepts only a complete https address, so a half-filled value never becomes a dead link.
    static func publicPage(_ address: String) -> URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host(), host.contains(".") else { return nil }
        return url
    }
}

/// Initials for the round account badge: "Alex" gives AL, "Ana Lima" gives AL.
enum PersonInitials {
    static func text(_ name: String) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace)
        guard let first = words.first else { return nil }
        guard words.count > 1, let last = words.last?.first else { return String(first.prefix(2)).uppercased() }
        return (String(first.prefix(1)) + String(last)).uppercased()
    }
}
