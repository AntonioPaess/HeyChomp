import Foundation

/// What Toni can prepare on the Mac today. Each one opens the right app with everything filled
/// in; the person is the one who sends or calls.
enum AssistantLinks {
    static func place(_ text: String) -> URL? { link("https://maps.apple.com/", ["q": text]) }

    static func whatsApp(_ text: String, phone: String = "") -> URL? {
        let digits = phone.filter(\.isASCIIDigit)
        return link("https://wa.me/\(digits)", ["text": text])
    }

    static func call(_ phone: String) -> URL? {
        let digits = phone.filter { $0.isASCIIDigit || $0 == "+" }
        return digits.filter(\.isASCIIDigit).count >= 3 ? URL(string: "tel:\(digits)") : nil
    }

    private static func link(_ base: String, _ query: [String: String]) -> URL? {
        guard query.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        var parts = URLComponents(string: base)
        parts?.queryItems = query.map { URLQueryItem(name: $0, value: $1.trimmingCharacters(in: .whitespacesAndNewlines)) }
        // "+" is a space for some sites.
        let encoded = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = encoded
        return parts?.url
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
