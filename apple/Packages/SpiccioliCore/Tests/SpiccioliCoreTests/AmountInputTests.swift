import Foundation
import Testing

@testable import SpiccioliCore

/// Presses keys written as text: digits, "," for the separator, "<" for delete.
private func typing(_ keys: String, from start: AmountInput = AmountInput()) -> AmountInput {
    var input = start
    for key in keys {
        switch key {
        case ",": input.press(.separator)
        case "<": input.press(.delete)
        default: input.press(.digit(Int(String(key))!))
        }
    }
    return input
}

@Suite("Typing an amount on the keypad")
struct AmountInputTests {
    @Test(arguments: [
        ("1250", "1250"),
        ("12,5", "12.5"),
        ("12,50", "12.50"),
        (",5", "0.5"),
        ("0,05", "0.05"),
        ("", "0"),
    ])
    func keysBecomeACanonicalAmount(keys: String, canonical: String) {
        #expect(typing(keys).canonical == canonical)
    }

    @Test func theDecimalIsExact() {
        #expect(typing("12,50").decimal == Decimal(string: "12.5"))
        #expect(typing("0,1").decimal + typing("0,2").decimal == Decimal(string: "0.3"))
    }

    @Test func noLeadingZeros() {
        #expect(typing("005").integerPart == "5")
        #expect(typing("0,05").canonical == "0.05")
    }

    @Test func aLoneZeroIsAnAmount() {
        let input = typing("0")
        #expect(!input.isEmpty)
        #expect(input.integerPart == "0")
        #expect(input.decimal == 0)
        #expect(typing("0<").isEmpty)
    }

    @Test func atMostTwoDecimalsAndOneSeparator() {
        #expect(typing("1,234").canonical == "1.23")
        #expect(typing("1,,2,").canonical == "1.2")
    }

    @Test func atMostSevenDigitsBeforeTheSeparator() {
        #expect(typing("123456789").integerPart == "1234567")
    }

    @Test func deleteRemovesTheLastKey() {
        #expect(typing("12,5<").canonical == "12")
        #expect(typing("12,5<").fraction == "")
        #expect(typing("12,5<<").fraction == nil)
        #expect(typing("12,5<<<<<").isEmpty)
    }

    @Test func aSeparatorAloneIsZeroWithASeparator() {
        let input = typing(",")
        #expect(!input.isEmpty)
        #expect(input.fraction == "")
        #expect(input.decimal == 0)
    }

    @Test(arguments: [("45", "45"), ("38.5", "38.5"), ("0.05", "0.05"), ("-12.30", "12.3")])
    func startsFromAnAmount(amount: String, canonical: String) {
        #expect(AmountInput(Decimal(string: amount)!).canonical == canonical)
    }

    @Test func startingFromZeroIsEmpty() {
        #expect(AmountInput(0).isEmpty)
    }
}
