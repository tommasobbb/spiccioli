import Foundation

// Classification rules: "if a movement looks like X, it means Y" (Modello dati, `Rule`).
// The engine is a pure function: blocks and rules in, mutations out. Every device runs it on
// the same data and gets the same answer, so it can run anywhere, any number of times.

/// Why a rule cannot be saved as it is. Raw values are the server's rejections.
public enum RuleError: String, Error, Equatable, Sendable {
    /// A rule with no condition would classify everything.
    case noCondition = "no_condition"
    /// Negative bounds, or the minimum above the maximum.
    case badAmountRange = "bad_amount_range"
    /// Checked only here: whether a category fits a kind is meaning, not a fact.
    case categoryDoesNotFitKind = "category_does_not_fit_kind"
    /// Only a transfer rule says where the money goes.
    case transferAccountNotATransfer = "transfer_account_not_a_transfer"
    /// Never to the account the rule looks at.
    case transferToSameAccount = "transfer_to_same_account"
}

extension Rule {
    /// The text a rule looks for, trimmed; empty means no text condition.
    public static func cleanText(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The same checks the server makes, plus the category fitting the kind. `category` is the
    /// one `categoryID` points to (nil when it has none).
    public func check(category: Category?) throws(RuleError) {
        let bounds = [amountMin, amountMax].compactMap { $0 }
        guard bounds.allSatisfy({ $0 >= 0 }) else { throw .badAmountRange }
        if let amountMin, let amountMax, amountMin > amountMax { throw .badAmountRange }
        guard Self.cleanText(text) != nil || accountID != nil || !bounds.isEmpty else {
            throw .noCondition
        }
        if let category, category.kind != kind.categoryKind { throw .categoryDoesNotFitKind }
        if let transferAccountID {
            guard kind == .transfer else { throw .transferAccountNotATransfer }
            guard transferAccountID != accountID else { throw .transferToSameAccount }
        }
    }

    /// Whether this rule can classify `movement`: it matches, and a transfer rule does not
    /// send the money to the account it comes from.
    func classifies(_ movement: Movement) -> Bool {
        matches(movement) && transferAccountID != movement.accountID
    }

    /// Whether every condition of this rule holds for `movement`.
    public func matches(_ movement: Movement) -> Bool {
        if let accountID, accountID != movement.accountID { return false }
        switch direction {
        case .any: break
        case .outflow: if movement.amount.amount >= 0 { return false }
        case .inflow: if movement.amount.amount <= 0 { return false }
        }
        let size = abs(movement.baseAmount.amount)
        if let amountMin, size < amountMin { return false }
        if let amountMax, size > amountMax { return false }
        if let text = Self.cleanText(text) {
            let needle = Self.folded(text)
            let haystacks = [movement.counterparty, movement.description].compactMap { $0 }
            return haystacks.contains { Self.folded($0).contains(needle) }
        }
        return true
    }

    /// Lowercase, without accents, with single spaces: "CAFFÈ  Nero" → "caffe nero".
    static func folded(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

/// Runs the rules over movements and says what to change.
public struct RuleEngine: Sendable {
    /// The valid rules, in the order they are tried.
    public let rules: [Rule]

    /// Invalid rules (say, one whose category changed kind) are left out, not fatal. With
    /// `accounts`, so are rules that name an account no longer among them (its bank was
    /// disconnected and its data removed): the server would refuse what they write, at every
    /// sync.
    public init(rules: [Rule], categories: [Category], accounts: [Account]? = nil) {
        let byID = Dictionary(
            categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accountIDs = accounts.map { Set($0.map(\.id)) }
        self.rules =
            rules
            .filter { rule in
                if let categoryID = rule.categoryID, byID[categoryID] == nil { return false }
                if let accountIDs,
                    [rule.accountID, rule.transferAccountID].contains(where: { id in
                        id.map { !accountIDs.contains($0) } ?? false
                    })
                {
                    return false
                }
                do {
                    try rule.check(category: rule.categoryID.flatMap { byID[$0] })
                    return true
                } catch {
                    return false
                }
            }
            .sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
    }

    /// The first rule that matches `movement`, if any.
    public func rule(for movement: Movement) -> Rule? {
        rules.first { $0.classifies(movement) }
    }

    /// The edits that bring `blocks` in line with the rules. Only blocks with a single split
    /// that no one but automatisms has touched (`.auto`, rule 3) are classified; the split keeps
    /// its id and amount and stays `.auto`, so a better rule may still correct it, while any edit
    /// of mine makes it `.user` and the rules stop. A generated half follows the split it
    /// mirrors, never a rule. A transfer rule toward an account in another currency writes in
    /// what arrived when the bank says it (`Transfers.suggestedAmount`, from `accounts`).
    /// Nothing changes: nothing is returned, so running it again is harmless. `newID` makes the
    /// mutations' ids.
    public func mutations(
        for blocks: [MovementBlock], accounts: [Account] = [], newID: () -> UUID
    ) -> [Mutation] {
        var mutations: [Mutation] = []
        for block in blocks {
            guard block.movement.mergedInto == nil, block.movement.origin != .generated,
                block.splits.count == 1,
                var split = block.splits.first, split.classifiedBy == .auto,
                let rule = rule(for: block.movement)
            else { continue }
            split.kind = rule.kind
            split.categoryID = rule.categoryID
            split.transferAccountID = rule.transferAccountID
            split.transferAmount = rule.transferAccountID
                .flatMap { id in accounts.first { $0.id == id } }
                .flatMap { Transfers.suggestedAmount(for: block, to: $0)?.amount }
            if split != block.splits[0] {
                mutations.append(
                    .replaceSplits(
                        id: newID(), movementID: block.movement.id,
                        baseSplitsVersion: block.splitsVersion, splits: [split]))
            }
            if rule.sure, block.movement.review == .new {
                mutations.append(
                    .setReview(id: newID(), movementID: block.movement.id, review: .seen))
            }
        }
        return mutations
    }

    /// Where `new` goes so that it wins for `movement`: just before the first rule that
    /// classifies it now (a new rule placed after it would never be tried), otherwise after all
    /// of them. `all` are every rule, invalid ones too, so their order is kept; positions become
    /// 0, 1, 2... Returns only what must be saved: `new` and the rules whose position changed.
    public func inserting(_ new: Rule, for movement: Movement, among all: [Rule]) -> [Rule] {
        var ordered =
            all
            .filter { $0.id != new.id }
            .sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
        let winner = rule(for: movement)
        let index = winner.flatMap { winner in ordered.firstIndex { $0.id == winner.id } }
        ordered.insert(new, at: index ?? ordered.endIndex)
        return ordered.enumerated().compactMap { position, rule in
            guard rule.id == new.id || rule.position != position else { return nil }
            var placed = rule
            placed.position = position
            return placed
        }
    }

    /// How many of `movements` a rule would match: the editor's preview.
    public static func matchCount(of rule: Rule, in movements: [Movement]) -> Int {
        movements.count { $0.mergedInto == nil && rule.matches($0) }
    }
}
