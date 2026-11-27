import Foundation
import Testing

@testable import SpiccioliCore

private func movement(title: String?, counterparty: String?, description: String) -> Movement {
    let money = eur("-2.00")
    return Movement(
        id: UUID(), accountID: UUID(), sourceRecordID: nil, date: day(27), bookingDate: day(27),
        amount: money, originalAmount: nil, baseAmount: money, counterparty: counterparty,
        description: description, title: title, status: .booked, origin: .manual,
        review: .seen, mergedInto: nil, transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)
    )
}

@Suite("A movement's name")
struct MovementNameTests {
    @Test func myTitleComesFirst() {
        let named = movement(title: "Cena", counterparty: "Bar Sport", description: "POS")
        #expect(named.name == "Cena")
    }

    @Test func thenWhoWasPaidThenTheDescription() {
        #expect(
            movement(title: nil, counterparty: "Bar Sport", description: "POS").name == "Bar Sport")
        #expect(movement(title: nil, counterparty: nil, description: "POS 123").name == "POS 123")
    }

    @Test func blankTextsAreSkipped() {
        #expect(movement(title: " ", counterparty: "", description: "POS").name == "POS")
    }

    @Test func aQuickAddWithoutAPlaceHasNoName() {
        #expect(movement(title: nil, counterparty: nil, description: "").name == nil)
    }
}
