import CoreLocation
import Foundation
import WeatherKit

/// As condições de agora pela Apple. Exige o app assinado com o WeatherKit; sem isso, quem chama
/// usa a outra fonte.
struct AppleForecast: Sendable {
    struct Now: Sendable, Equatable { var temperature: Double, feelsLike: Double, date: Date, code: Int, isDay: Bool, timezone: String }
    /// A página com as fontes dos dados, que a Apple pede junto da marca.
    static let sources = URL(string: "https://developer.apple.com/weatherkit/data-source-attribution/")!
    static let brand = "\u{F8FF} Weather"

    static func now(_ latitude: Double, _ longitude: Double) async throws -> Now {
        let place = CLLocation(latitude: latitude, longitude: longitude)
        async let marks = try? CLGeocoder().reverseGeocodeLocation(place)
        let current = try await WeatherService.shared.weather(for: place, including: .current)
        guard let zone = await marks?.first?.timeZone else { throw URLError(.cannotParseResponse) }
        return Now(temperature: current.temperature.converted(to: .celsius).value, feelsLike: current.apparentTemperature.converted(to: .celsius).value,
                   date: current.date, code: code(current.condition), isDay: current.isDaylight, timezone: zone.identifier)
    }

    /// Para a tabela de códigos que o desenho e os textos do clima já usam.
    static func code(_ condition: WeatherCondition) -> Int {
        switch condition {
        case .clear, .hot, .frigid, .breezy, .windy: 0
        case .mostlyClear, .partlyCloudy, .sunFlurries, .sunShowers: 2
        case .mostlyCloudy, .cloudy, .blowingDust: 3
        case .foggy, .haze, .smoky: 45
        case .drizzle, .freezingDrizzle: 51
        case .rain, .heavyRain, .freezingRain, .sleet, .hail: 61
        case .snow, .heavySnow, .flurries, .blizzard, .blowingSnow, .wintryMix: 71
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms, .tropicalStorm, .hurricane: 95
        @unknown default: 3
        }
    }
}
