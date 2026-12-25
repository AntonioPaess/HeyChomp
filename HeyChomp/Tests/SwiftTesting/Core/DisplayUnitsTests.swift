import Foundation
import Testing

extension LogicTests {
  @Suite @MainActor struct DisplayUnitsTests {
    @Test("G33.145 a mesma quantia sai na moeda escolhida e, sem cotação, fica na de origem")
    func money() throws {
      let f = try TestDefaults(); defer { f.cleanup() }
      let units = DisplayUnits(defaults: f.value, locale: Locale(identifier: "pt_BR"))
      f.value.set("pt-BR", forKey: "appearance.introductionLanguage")
      #expect(units.currency == .brl && units.measure == .metric)
      #expect(units.money(10, from: .usd) == "US$\u{a0}10,00", "Sem câmbio, não inventa real")
      units.setRate(5, .brl); units.setRate(Decimal(string: "0.8"), .gbp); units.setRate(0, .gbp)
      #expect(units.money(10, from: .usd) == "R$\u{a0}50,00" && units.money(50, from: .brl) == "R$\u{a0}50,00")
      f.value.set("USD", forKey: DisplayUnits.currencyKey)
      #expect(units.money(50, from: .brl) == "US$\u{a0}10,00" && units.round(100, from: .brl) == "US$\u{a0}20" && units.round(51, from: .brl) == "US$\u{a0}10,20")
      #expect(units.money(Decimal(string: "0.01")!, from: .brl) == "< US$\u{a0}0,01")
      f.value.set("GBP", forKey: DisplayUnits.currencyKey)
      #expect(units.money(50, from: .brl) == "£\u{a0}8,00" && units.convert(8, from: .gbp, to: .brl) == 50)
      f.value.set("EUR", forKey: DisplayUnits.currencyKey)
      #expect(units.money(50, from: .brl) == "R$\u{a0}50,00", "Euro ainda sem cotação")
      f.value.set("en", forKey: "appearance.introductionLanguage")
      #expect(units.money(1234, from: .brl) == "R$\u{a0}1,234.00")
    }

    @Test("G33.146 medidas seguem a região até a pessoa escolher, e a equipe recebe a escolha")
    func measures() throws {
      let f = try TestDefaults(); defer { f.cleanup() }
      let us = DisplayUnits(defaults: f.value, locale: Locale(identifier: "en_US"))
      #expect(us.measure == .imperial && us.currency == .usd && us.degrees(28) == 82 && us.degreeSymbol == "°F")
      #expect(us.instruction.contains("libra") && us.instruction.contains("US$"))
      f.value.set("metric", forKey: DisplayUnits.measureKey)
      #expect(us.degrees(28.4) == 28 && us.degreeSymbol == "°C" && us.instruction.contains("kg"))
    }

    @Test("G33.147 cotação de outra moeda não é aceita no lugar da pedida")
    func quote() throws {
      let quote = try JSONDecoder().decode(ExchangeQuote.self, from: Data(#"{"date":"2026-12-25","base":"USD","quote":"GBP","rate":0.78229}"#.utf8))
      #expect(quote.valid(for: "GBP") && !quote.valid && !quote.valid(for: "EUR"))
    }
  }
}
