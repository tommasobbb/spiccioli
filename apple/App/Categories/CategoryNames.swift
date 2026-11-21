import Foundation
import SpiccioliCore

extension Category {
    /// What to show: the user's name, else the translation of a default category's key.
    var displayName: String {
        name ?? defaultName ?? "Senza nome"
    }

    /// A default category's name in the user's language (Localizable.xcstrings, "category.<key>").
    var defaultName: String? {
        guard let key else { return nil }
        let lookup = "category.\(key)"
        let translated = Bundle.main.localizedString(forKey: lookup, value: nil, table: nil)
        return translated == lookup ? key : translated  // a key the app does not know yet
    }
}

extension CategoryKind {
    var label: String {
        switch self {
        case .expense: "Spese"
        case .income: "Entrate"
        }
    }
}

extension SplitKind? {
    /// The kinds a user can pick, "not classified yet" first.
    static let choices: [SplitKind?] = [nil, .expense, .income, .transfer, .refund]

    var label: String {
        switch self {
        case nil: "Da classificare"
        case .expense: "Spesa"
        case .income: "Entrata"
        case .transfer: "Giroconto"
        case .refund: "Rimborso"
        }
    }
}
