import Testing

@testable import SpiccioliCore

@Suite("A bank's icon")
struct BankIconTests {
    /// The names Enable Banking gives Italian banks, as its logo URLs spell them.
    @Test(arguments: [
        ("Intesa Sanpaolo", "intesa-sanpaolo"),
        ("FinecoBank", "fineco"),
        ("UniCredit", "unicredit"),
        ("BancoPosta", "poste"),
        ("Banca Nazionale del Lavoro", "bnl"),
        ("BPER Banca", "bper"),
        ("Banco BPM", "banco-bpm"),
        ("Credit Agricole Italia", "credit-agricole"),
        ("Banca Mediolanum", "mediolanum"),
        ("Banca Sella", "sella"),
        ("ING", "ing"),
        ("Banca Monte dei Paschi di Siena", "mps"),
        ("illimity Bank", "illimity"),
        ("Banca Generali", "banca-generali"),
        ("Deutsche Bank", "deutsche-bank"),
        ("Isybank", "isybank"),
        ("N26", "n26"),
        ("Revolut", "revolut"),
        ("PayPal", "paypal"),
        ("BBVA", "bbva"),
        ("Wise", "wise"),
        ("Trade Republic", "trade-republic"),
    ])
    func knownBanksHaveTheirIcon(name: String, key: String) {
        #expect(BankIcon.key(for: name) == key)
    }

    @Test func caseAndAccentsDoNotMatter() {
        #expect(BankIcon.key(for: "Crédit Agricole Italia") == "credit-agricole")
        #expect(BankIcon.key(for: "  unicredit ") == "unicredit")
    }

    @Test func wordsMatchWhole() {
        // "ing" is the end of "Banking", not ING; "wise" is not "Otherwise".
        #expect(BankIcon.key(for: "Online Banking") == nil)
        #expect(BankIcon.key(for: "Otherwise Bank") == nil)
    }

    @Test func otherBanksHaveNone() {
        #expect(BankIcon.key(for: "Fake Bank") == nil)
        #expect(BankIcon.key(for: "Banca Popolare di Sondrio") == nil)
        #expect(BankIcon.key(for: "") == nil)
    }

    @Test func everyKeyIsUnique() {
        let keys = BankIcon.known.map(\.key)
        #expect(Set(keys).count == keys.count)
    }
}
