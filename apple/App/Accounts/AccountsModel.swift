import Foundation
import Observation
import SpiccioliCore
import SpiccioliStore

/// Every account with its balance, as the local store has them, and the manual ones edited
/// offline: create, rename, archive, count the cash.
@Observable @MainActor
final class AccountsModel {
    private(set) var accounts: [Account] = []
    private(set) var balances: [UUID: Money] = [:]
    /// When each balance was last seen: the bank's latest, or my last count.
    private(set) var balanceDates: [UUID: Date] = [:]
    var message: String?
    private let store: LocalStore
    private let engine: SyncEngine
    /// What the summary counts in. Fixed for now: the user cannot choose it yet.
    let baseCurrency = "EUR"

    /// What a new manual account can be in: the base currency first.
    var currencyChoices: [String] { Currencies.choices(base: baseCurrency) }

    init(store: LocalStore, engine: SyncEngine) {
        self.store = store
        self.engine = engine
    }

    /// Accounts a movement can be typed on now.
    var active: [Account] { accounts.filter { !$0.isArchived } }

    /// "Pagato con" in Spesa rapida: the accounts kept by hand first (they never arrive on their
    /// own; cash leads), then the bank's. Not cash nobody follows: an expense there would not
    /// count (the full form still allows it, with a warning).
    var quickAddAccounts: [Account] {
        let usable = active.filter { !$0.isUntrackedCash }
        let manual = usable.filter(\.isManual)
        let cash = manual.filter { $0.key == "cash" }
        return cash + manual.filter { $0.key != "cash" } + usable.filter { !$0.isManual }
    }

    /// The accounts whose balance makes "Saldo dei conti": active, without cash nobody follows.
    var counted: [Account] { active.filter { !$0.isUntrackedCash } }

    /// Their balances added up: the base currency in one figure, other currencies apart (no
    /// exchange rates on the device: those are the server's facts).
    var total: (base: Money, others: [Money])? {
        try? Balances.total(counted.compactMap { balances[$0.id] }, in: baseCurrency)
    }

    /// The most recent moment a balance of an active account was seen.
    var lastUpdate: Date? { active.compactMap { balanceDates[$0.id] }.max() }

    func account(id: UUID?) -> Account? {
        id.flatMap { id in accounts.first { $0.id == id } }
    }

    /// Follows the store for as long as the app runs.
    func observe() async {
        await withTaskGroup { group in
            group.addTask { await self.observeAccounts() }
            group.addTask { await self.observeBalances() }
            group.addTask { await self.observeBalanceDates() }
        }
    }

    private func observeAccounts() async {
        do {
            for try await accounts in store.accountUpdates() { self.accounts = accounts }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura dei conti non riuscita."
        }
    }

    private func observeBalances() async {
        do {
            for try await balances in store.balanceUpdates() { self.balances = balances }
        } catch {
            return
        }
    }

    private func observeBalanceDates() async {
        do {
            for try await dates in store.balanceDateUpdates() { balanceDates = dates }
        } catch {
            return
        }
    }

    func create(name: String, type: AccountType, currency: String) {
        edit { try store.createAccount(name: name, type: type, currency: currency) }
    }

    /// Any account: a manual one is saved whole, a bank or Satispay one changes only its name.
    func rename(_ account: Account, to name: String) {
        var renamed = account
        renamed.name = Category.cleanName(name)
        // An account the server made or imported, renamed to its default name, keeps the
        // default (translated, or following its type).
        let hasDefault = account.key != nil || !account.isManual
        if hasDefault, renamed.name == renamed.displayNameWithoutName {
            renamed.name = nil
        }
        guard renamed.name != account.name else { return }
        if account.isManual {
            edit { try store.saveAccount(renamed) }
        } else {
            edit { try store.renameAccount(account.id, to: renamed.name) }
        }
    }

    func setArchived(_ account: Account, _ archived: Bool) {
        var changed = account
        changed.archivedAt = archived ? Date() : nil
        edit { try store.saveAccount(changed) }
    }

    /// Off: what I withdraw into this cash counts as spent at once (only for cash).
    func setTracked(_ account: Account, _ tracked: Bool) {
        var changed = account
        changed.isTracked = tracked
        edit { try store.saveAccount(changed) }
    }

    /// The cash accounts whose withdrawals the summary counts as spending.
    var untrackedCash: Set<UUID> { Set(accounts.filter(\.isUntrackedCash).map(\.id)) }

    /// The meal voucher accounts: the summary says how much of each total they are.
    var mealVouchers: Set<UUID> { Set(accounts.filter(\.isMealVouchers).map(\.id)) }

    /// "Conta i contanti": what I counted becomes the balance; the gap a movement unless
    /// `recordDifference` is false ("correggi solo il saldo").
    func countCash(_ account: Account, counted: Decimal, recordDifference: Bool) -> Bool {
        guard let money = try? Money(counted, currency: account.currency) else {
            message = "Importo non valido."
            return false
        }
        return edit {
            try store.countCash(
                accountID: account.id, counted: money, baseCurrency: baseCurrency,
                recordDifference: recordDifference)
        }
    }

    /// How a count compares with the balance the app expects; nil without a balance.
    func gap(of account: Account, counted: Decimal) -> CashCount.Gap? {
        guard let expected = balances[account.id],
            let money = try? Money(counted, currency: account.currency)
        else { return nil }
        return CashCount.Gap(counted: money, expected: expected)
    }

    nonisolated static func parseAmount(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")
        return Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX"))
    }

    @discardableResult
    private func edit(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            message = nil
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

extension Account {
    /// The translated name of an account the server made, ignoring the user's name.
    fileprivate var displayNameWithoutName: String {
        var copy = self
        copy.name = nil
        return copy.displayName
    }
}
