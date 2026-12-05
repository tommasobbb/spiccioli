import Foundation
import Observation
import SpiccioliCore
import SpiccioliStore

/// The user's rules as the local store has them, and editing them offline. After every edit
/// the rules run at once over the movements on this device, then the changes go to the server.
@Observable @MainActor
final class RulesModel {
    private(set) var rules: [Rule] = []
    private(set) var accounts: [Account] = []
    var message: String?
    private let store: LocalStore
    private let engine: SyncEngine
    private let toasts: ToastCenter

    init(store: LocalStore, engine: SyncEngine, toasts: ToastCenter) {
        self.store = store
        self.engine = engine
        self.toasts = toasts
    }

    /// Follows the store for as long as the screen is open.
    func observe() async {
        accounts = (try? store.accounts()) ?? []
        do {
            for try await rules in store.ruleUpdates() { self.rules = rules }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura delle regole non riuscita."
        }
    }

    func account(id: UUID?) -> Account? {
        id.flatMap { id in accounts.first { $0.id == id } }
    }

    /// A blank rule, placed after the others.
    func newDraft() -> RuleDraft {
        RuleDraft(position: (try? store.nextRulePosition()) ?? rules.count)
    }

    /// A rule that would catch movements like this one: same counterparty (or description),
    /// same account, same sign, and what the movement is now.
    func draft(from block: MovementBlock) -> RuleDraft {
        var draft = newDraft()
        let movement = block.movement
        draft.text = movement.counterparty ?? movement.description
        draft.accountID = movement.accountID
        draft.direction = movement.amount.isNegative ? .outflow : .inflow
        if let split = block.splits.first, block.splits.count == 1, let kind = split.kind {
            draft.kind = kind
            draft.categoryID = split.categoryID
            draft.transferAccountID = split.transferAccountID
        }
        return draft
    }

    func draft(of rule: Rule) -> RuleDraft { RuleDraft(rule) }

    /// "Ricordalo": movements like this one mean `kind` and `category` from now on. The rule
    /// proposes, it does not decide (not sure: the movement stays to review), and goes just
    /// before the rule that wins for this movement now, so it wins next time. Nothing is
    /// created when the winning rule already says the same. Returns the rule made, if any.
    func remember(_ block: MovementBlock, kind: SplitKind, category: Category?) -> UUID? {
        var draft = draft(from: block)
        draft.kind = kind
        draft.categoryID = category?.id
        draft.transferAccountID = nil
        draft.sure = false
        let new: Rule
        do {
            new = try draft.rule()
        } catch {
            message = error.message
            return nil
        }
        do {
            let all = try store.rules()
            let engine = RuleEngine(
                rules: all, categories: try store.categories(), accounts: try store.accounts())
            if let winner = engine.rule(for: block.movement), winner.kind == new.kind,
                winner.categoryID == new.categoryID
            {
                return nil
            }
            let saved = engine.inserting(new, for: block.movement, among: all)
            return edit { try store.saveRules(saved) } ? new.id : nil
        } catch {
            message = "Regola non salvata."
            return nil
        }
    }

    /// Whether "Ricordalo" makes sense: only a clean counterparty (the shop's name) catches
    /// the next movements, the bank's description changes every time.
    static func canRemember(_ block: MovementBlock) -> Bool {
        Rule.cleanText(block.movement.counterparty) != nil
    }

    /// How many movements on this device the rule would catch now, among those shown.
    func matchCount(of draft: RuleDraft) -> Int? {
        guard let rule = try? draft.rule(), let blocks = try? store.movementBlocks(),
            let window = try? store.trackingWindow()
        else { return nil }
        return RuleEngine.matchCount(of: rule, in: window.shown(blocks).map(\.movement))
    }

    /// True when saved; otherwise `message` says why.
    func save(_ draft: RuleDraft) -> Bool {
        let rule: Rule
        do {
            rule = try draft.rule()
        } catch {
            message = error.message
            return false
        }
        return edit { try store.saveRule(rule) }
    }

    func delete(_ rule: Rule) {
        var held: HeldEdits?
        guard edit({ held = try store.deleteRule(id: rule.id) }), let held else { return }
        toasts.play(.light)
        toasts.show(
            "Regola eliminata",
            undo: ToastCenter.Undo(
                perform: { self.edit { try self.store.takeBack(held) } },
                expire: { self.edit { self.store.release(held) } }))
    }

    /// Drag and drop: every rule whose place changed gets its new position.
    func reorder(from source: IndexSet, to destination: Int) {
        var reordered = rules
        reordered.move(fromOffsets: source, toOffset: destination)
        let changed: [Rule] = reordered.enumerated().compactMap { position, rule in
            guard rule.position != position else { return nil }
            var moved = rule
            moved.position = position
            return moved
        }
        guard !changed.isEmpty else { return }
        // The list shows the new order at once, as it drops the row: the store's answer comes a
        // moment later, and waiting for it makes the rows jump back and forth.
        let byID = Dictionary(uniqueKeysWithValues: changed.map { ($0.id, $0) })
        rules = rules.map { byID[$0.id] ?? $0 }
            .sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
        edit { try store.saveRules(changed) }
    }

    /// Saves locally, runs the rules on this device, then tries to send everything.
    @discardableResult
    private func edit(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            try store.applyAutomations()
            message = nil
        } catch StoreError.invalidRule(let error) {
            message = error.message
            return false
        } catch StoreError.categoryNotFound {
            message = "La categoria non c'è più."
            return false
        } catch {
            message = "Modifica non salvata."
            return false
        }
        Task {
            if let note = await syncNote(engine, reportingUnreachable: false) { message = note }
        }
        return true
    }
}

/// A rule being edited: amounts stay text until saved, as the user types them ("1,50").
struct RuleDraft: Equatable {
    var id = UUID.v7()
    var position: Int
    var text = ""
    var accountID: UUID?
    var direction = RuleDirection.outflow
    var amountMin = ""
    var amountMax = ""
    var kind = SplitKind.expense
    var categoryID: UUID?
    var transferAccountID: UUID?
    var sure = false

    init(position: Int) { self.position = position }

    init(_ rule: Rule) {
        id = rule.id
        position = rule.position
        text = rule.text ?? ""
        accountID = rule.accountID
        direction = rule.direction
        amountMin = rule.amountMin.map(Self.format) ?? ""
        amountMax = rule.amountMax.map(Self.format) ?? ""
        kind = rule.kind
        categoryID = rule.categoryID
        transferAccountID = rule.transferAccountID
        sure = rule.sure
    }

    func rule() throws(DraftError) -> Rule {
        Rule(
            id: id, position: position, text: Rule.cleanText(text), accountID: accountID,
            direction: direction, amountMin: try Self.parse(amountMin),
            amountMax: try Self.parse(amountMax), kind: kind,
            categoryID: kind.categoryKind == nil ? nil : categoryID,
            transferAccountID: kind == .transfer ? transferAccountID : nil, sure: sure)
    }

    enum DraftError: Error { case badAmount }

    /// Empty = no bound. Accepts a comma or a dot.
    private static func parse(_ text: String) throws(DraftError) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")
        guard !trimmed.isEmpty else { return nil }
        guard let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX"))
        else { throw .badAmount }
        return value
    }

    private static func format(_ value: Decimal) -> String {
        value.formatted(.number.grouping(.never))
    }
}

extension RuleError {
    var message: String {
        switch self {
        case .noCondition: "Serve almeno una condizione: testo, conto o importo."
        case .badAmountRange: "Gli importi non vanno bene: il minimo supera il massimo?"
        case .categoryDoesNotFitKind: "La categoria non va d'accordo con la natura."
        case .transferAccountNotATransfer: "Solo un giroconto va verso un altro conto."
        case .transferToSameAccount: "Un giroconto non va verso il conto da cui parte."
        }
    }
}

extension RuleDraft.DraftError {
    var message: String { "Importo non valido: scrivi per esempio 2,50." }
}

extension RuleDirection {
    var label: String {
        switch self {
        case .any: "Entrate e uscite"
        case .outflow: "Solo uscite"
        case .inflow: "Solo entrate"
        }
    }
}
