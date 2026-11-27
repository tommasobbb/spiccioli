import Foundation
import Testing

@testable import SpiccioliCore

@Suite("Categories offered by Spesa rapida")
struct RecentCategoriesTests {
    let bar = category("Bar", position: 3)
    let groceries = category("Spesa", position: 1)
    let parking = category("Parcheggio", position: 2)
    let home = category("Casa", position: 0)
    let salary = category("Stipendio", kind: .income, position: 0)

    var tree: CategoryTree { CategoryTree([bar, groceries, parking, home, salary]) }

    func typed(_ category: Category?, day: CalendarDay, on account: Account = cashAccount)
        -> MovementBlock
    {
        try! MovementBlock.typed(
            account: account, date: day, amount: eur(category?.kind == .income ? "10" : "-5"),
            baseCurrency: "EUR", counterparty: nil,
            kind: category?.kind == .income
                ? .income : .expense,
            category: category)
    }

    @Test func theLastCategoriesITypedComeFirst() {
        let blocks = [typed(groceries, day: day(18)), typed(bar, day: day(20))]

        let offered = RecentCategories.suggested(.expense, blocks: blocks, tree: tree)

        #expect(offered.map(\.name) == ["Bar", "Spesa", "Casa"])
    }

    @Test func aCategoryIsOfferedOnce() {
        let blocks = [typed(bar, day: day(20)), typed(bar, day: day(19))]

        let offered = RecentCategories.suggested(.expense, blocks: blocks, tree: tree)

        #expect(offered.map(\.name) == ["Bar", "Casa", "Spesa"])
    }

    @Test func withNothingTypedTheTopCategoriesInOrder() {
        let offered = RecentCategories.suggested(.expense, blocks: [], tree: tree)

        #expect(offered.map(\.name) == ["Casa", "Spesa", "Parcheggio"])
    }

    @Test func onlyCategoriesOfTheKind() {
        let blocks = [typed(salary, day: day(20)), typed(bar, day: day(19))]

        #expect(
            RecentCategories.suggested(.income, blocks: blocks, tree: tree).map(\.name)
                == ["Stipendio"])
        #expect(
            RecentCategories.suggested(.expense, blocks: blocks, tree: tree).first?.name == "Bar")
    }

    @Test func archivedCategoriesAreNotOffered() {
        let old = category("Vecchia", position: 9, archived: true)
        let blocks = [typed(old, day: day(20))]

        let offered = RecentCategories.suggested(
            .expense, blocks: blocks, tree: CategoryTree([old, home]))

        #expect(offered.map(\.name) == ["Casa"])
    }

    @Test func bankMovementsDoNotCount() {
        var fromBank = typed(parking, day: day(21))
        fromBank.movement = Movement(
            id: fromBank.movement.id, accountID: bankAccount.id, sourceRecordID: UUID(),
            date: day(21), bookingDate: day(21), amount: eur("-5"), originalAmount: nil,
            baseAmount: eur("-5"), counterparty: nil, description: "", title: nil,
            status: .booked, origin: .source, review: .seen, mergedInto: nil, transferWith: nil,
            createdAt: Date())

        let offered = RecentCategories.suggested(.expense, blocks: [fromBank], tree: tree)

        #expect(offered.first?.name == "Casa")
    }
}
