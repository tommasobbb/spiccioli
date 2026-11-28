import Foundation
import SpiccioliAPI
import SpiccioliCore

extension Account {
    /// The user's name, else the translation of the key of an account the server made, else
    /// its type (a bank account whose name I cleared).
    var displayName: String { name ?? accountName(forKey: key) ?? type.label }
}

extension RemoteAccount {
    var displayName: String { name ?? accountName(forKey: key) ?? "Conto" }
}

/// Localizable.xcstrings, "account.<key>".
private func accountName(forKey key: String?) -> String? {
    guard let key else { return nil }
    let lookup = "account.\(key)"
    let translated = Bundle.main.localizedString(forKey: lookup, value: nil, table: nil)
    return translated == lookup ? key : translated
}

extension AccountType {
    /// The types a manual account can have, in the order to offer them.
    static let manualChoices: [AccountType] = [
        .cash, .mealVouchers, .deposit, .investments, .wallet, .other,
    ]

    var label: String {
        switch self {
        case .current: "Conto corrente"
        case .card: "Carta"
        case .savings: "Risparmio"
        case .wallet: "Portafoglio digitale"
        case .cash: "Contanti"
        case .satispay: "Satispay"
        case .mealVouchers: "Buoni pasto"
        case .deposit: "Conto deposito"
        case .investments: "Investimenti"
        case .other: "Altro"
        }
    }
}
