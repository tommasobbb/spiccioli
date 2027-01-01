import SpiccioliCore

// Meal vouchers count in the totals, but the interface always says how much of each they are
// (decision log): the wording, in one place.

extension Money {
    /// "di cui 80,00 € in buoni pasto", under a total that counts them; nil when there are none.
    @MainActor
    var vouchersNote: String? { amount == 0 ? nil : "di cui \(shown()) in buoni pasto" }

    /// The same where there is little room: "di cui 80,00 € in buoni".
    @MainActor
    var shortVouchersNote: String? { amount == 0 ? nil : "di cui \(shown()) in buoni" }
}

/// "Buoni pasto: 140 € in entrata, 80 € in uscita": the vouchers inside two totals; nil when there
/// are none.
@MainActor
func vouchersNote(income: Money, expenses: Money) -> String? {
    let parts = [(income, "in entrata"), (expenses, "in uscita")]
        .filter { $0.0.amount != 0 }
        .map { "\($0.0.shown(wholeUnits: true)) \($0.1)" }
    return parts.isEmpty ? nil : "Buoni pasto: " + parts.joined(separator: ", ")
}
