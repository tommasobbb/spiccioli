import SpiccioliCore

/// The balances in other currencies under the total: no exchange rates on the device, so they
/// are said apart. "+120,00 £ in altre valute", "+120,00 £ e −30,00 CHF in altre valute".
enum OtherCurrencies {
    static func line(_ others: [Money]) -> String? {
        guard !others.isEmpty else { return nil }
        let amounts = others.map {
            $0.amount.formatted(.currency(code: $0.currency).sign(strategy: .always()))
        }
        return "\(amounts.formatted(.list(type: .and))) in altre valute"
    }
}
