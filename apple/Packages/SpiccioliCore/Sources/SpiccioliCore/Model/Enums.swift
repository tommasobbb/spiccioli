// The data model's enums (Modello dati, glossary). Raw values are the API strings.

/// Pending until the bank books it (stato: provvisorio, confermato).
public enum MovementStatus: String, Sendable, CaseIterable {
    case pending, booked
}

/// How a movement was born (origine). Never changes, not even after reconciliation.
public enum Origin: String, Sendable, CaseIterable {
    case source, manual, generated
}

/// Whether I have looked at a movement (revisione: da vedere, visto, da rivedere).
public enum Review: String, Sendable, CaseIterable {
    case new, seen
    case needsReview = "needs_review"
}

/// What a piece of a movement is (natura). Nil on a split means "not classified yet".
public enum SplitKind: String, Sendable, CaseIterable {
    case expense, income, transfer, refund
}

/// Whether a category is for expenses or for income.
public enum CategoryKind: String, Sendable, CaseIterable {
    case expense, income
}

/// Who classified a split. Rules and suggestions change only `.auto` splits (rule 3).
public enum ClassifiedBy: String, Sendable, CaseIterable {
    case auto, user
}

/// What a suggestion links (suggerimento): two movements that are the same payment, a refund
/// and the expense it pays back, two movements that are the halves of one transfer, an expense
/// and the event it was paid in.
public enum SuggestionKind: String, Sendable, CaseIterable {
    case merge, refund, transfer, event, funding, trip
}

public enum AccountType: String, Sendable, CaseIterable {
    case current, card, savings, wallet, cash, satispay, deposit, investments, other
    case mealVouchers = "meal_vouchers"
}

/// Where an account's movements come from (alimentato da).
public enum Feed: String, Sendable, CaseIterable {
    case bank, csv, manual
}

/// Booked (contabile) or available (disponibile).
public enum BalanceType: String, Sendable, CaseIterable {
    case booked, available
}

public enum ConnectionStatus: String, Sendable, CaseIterable {
    case pending, active, revoked, disconnected
}

/// Which movements a rule looks at, by the sign of their amount.
public enum RuleDirection: String, Sendable, CaseIterable {
    case any
    /// Money leaving the account (negative amount).
    case outflow
    case inflow
}
