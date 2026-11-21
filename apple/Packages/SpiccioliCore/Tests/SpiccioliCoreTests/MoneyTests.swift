import Foundation
import SpiccioliCore
import Testing

@Suite("Money")
struct MoneyTests {
    @Test func parsingKeepsTheExactValue() throws {
        let money = try Money(parsing: "0.1", currency: "EUR")

        #expect(money.amount == Decimal(string: "0.1"))
    }

    @Test func jsonRoundTripUsesAStringAmount() throws {
        let money = try Money(parsing: "-32.10", currency: "EUR")

        let data = try JSONEncoder().encode(money)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(object["amount"] is String)
        #expect(try JSONDecoder().decode(Money.self, from: data) == money)
    }

    @Test func decodesTheBackendFormat() throws {
        let json = Data(#"{"amount": "-32.10", "currency": "EUR"}"#.utf8)

        let money = try JSONDecoder().decode(Money.self, from: json)

        #expect(money == (try Money(parsing: "-32.1", currency: "EUR")))
    }

    @Test func numericJSONAmountIsRejected() {
        let json = Data(#"{"amount": -32.1, "currency": "EUR"}"#.utf8)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Money.self, from: json)
        }
    }

    @Test(arguments: ["eur", "EURO", "", "E1R"])
    func invalidCurrencyIsRejected(currency: String) {
        #expect(throws: MoneyError.invalidCurrency(currency)) {
            try Money(parsing: "1", currency: currency)
        }
    }

    @Test(arguments: ["dieci", "12abc", "1,5", "", "1e3"])
    func invalidAmountIsRejected(amount: String) {
        #expect(throws: MoneyError.invalidAmount(amount)) {
            try Money(parsing: amount, currency: "EUR")
        }
    }

    @Test func addAndSubtractSameCurrency() throws {
        let a = try Money(parsing: "100.00", currency: "EUR")
        let b = try Money(parsing: "-25.50", currency: "EUR")

        #expect(try a.adding(b) == Money(parsing: "74.50", currency: "EUR"))
        #expect(try a.subtracting(b) == Money(parsing: "125.50", currency: "EUR"))
    }

    @Test func combiningDifferentCurrenciesThrows() throws {
        let euros = try Money(parsing: "1", currency: "EUR")
        let dollars = try Money(parsing: "1", currency: "USD")

        #expect(throws: MoneyError.currencyMismatch("EUR", "USD")) {
            try euros.adding(dollars)
        }
    }

    @Test func negationAndSign() throws {
        let expense = try Money(parsing: "-3.00", currency: "EUR")

        #expect(expense.isNegative)
        #expect(!(-expense).isNegative)
    }
}
