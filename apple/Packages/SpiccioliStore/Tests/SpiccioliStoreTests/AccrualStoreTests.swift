import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

@Suite("Accrual in the store")
struct AccrualStoreTests {
    let carTax = Accrual(
        start: CalendarMonth(containing: try! CalendarDay(year: 2026, month: 3, day: 1)),
        months: 12)

    @Test func aSplitFromTheServerKeepsItsAccrual() throws {
        let store = try LocalStore.inMemory()
        var tax = split("-1.20", kind: .expense)
        tax.accrual = carTax

        try store.apply(page(3, [coffee(splits: [tax])]))

        #expect(try store.movementBlocks().first?.splits.first?.accrual == carTax)
    }

    @Test func anAccrualISetShowsAtOnceAndReachesTheServer() async throws {
        let server = FakeServer()
        await server.add(bank())
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()
        let bollo = await server.arriveFromBank(bankCoffee("-145.37"))
        try await engine.sync()
        var tax = bollo.splits[0]
        tax.kind = .expense
        tax.classifiedBy = .user
        tax.accrual = carTax

        try phone.replaceSplits([tax], movementID: bollo.id)

        let shown = try phone.movementBlocks().first { $0.id == bollo.id }
        #expect(shown?.splits.first?.accrual == carTax)  // at once, even offline
        try await engine.sync()
        #expect(try stored(phone, bollo.id)?.splits.first?.accrual == carTax)
        #expect(try phone.pendingEditCount() == 0)
    }
}
