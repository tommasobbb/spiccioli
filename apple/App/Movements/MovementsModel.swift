import Foundation
import Observation
import SpiccioliAPI
import SpiccioliCore
import SpiccioliStore

/// State of the movements screens: the movements as the local store has them (with this
/// device's pending edits on top), editing them offline, and syncing with the server.
@Observable @MainActor
final class MovementsModel {
    /// Every movement, also those before the tracking start: for lookups, advances, balances.
    private(set) var blocks: [MovementBlock] = [] {
        didSet { shown = window.shown(blocks) }
    }
    /// The first payment day the app shows ("Traccio da…", synced across devices).
    var window: TrackingWindow {
        didSet { shown = window.shown(blocks) }
    }
    /// The movements to look at: those paid from the tracking start on. Lists, the Inbox and
    /// counts read these.
    private(set) var shown: [MovementBlock] = []
    /// What the app asks me to confirm: doubtful merges, transfers between my accounts,
    /// refunds of an open advance.
    private(set) var suggestions: [Suggestion] = []
    /// Edits made on this device that the server does not have yet.
    private(set) var pendingEdits = 0
    private(set) var hasLoaded = false
    /// What the advances and refunds of every movement mean (my share, settled...): computed
    /// again each time the movements change.
    private(set) var advances = Advances([])
    /// Everyone I named, by name: who owes me, who sent a refund.
    private(set) var people: [Person] = []
    var message: String?
    /// What the last sync met (offline, a bank not answering…): banners on Home, Inbox, Movimenti.
    var syncNotices: [SyncNotice] = []
    let store: LocalStore
    private let engine: SyncEngine
    private let client: SpiccioliClient
    private let toasts: ToastCenter

    init(
        store: LocalStore, engine: SyncEngine, client: SpiccioliClient, toasts: ToastCenter,
        message: String? = nil
    ) {
        self.store = store
        self.engine = engine
        self.client = client
        self.toasts = toasts
        self.message = message
        // Read now, not observed later: no flash of the old movements at launch.
        window = (try? store.trackingWindow()) ?? .always
    }

    /// Movements grouped by payment day, newest day first, each day with its total; only one
    /// account's when `account` is set, only those matching `search` when it is not empty.
    func days(account: UUID? = nil, search: String = "") -> [MovementList.Day] {
        MovementList.days(of: shown, account: account, search: search)
    }

    func block(id: UUID) -> MovementBlock? {
        blocks.first { $0.id == id }
    }

    /// The Inbox's movements: not seen yet, the ones to look at again first.
    var inbox: [MovementBlock] { Inbox.movements(in: shown) }

    /// The latest payment day on these accounts (for Satispay: the last export imported).
    func lastPaymentDay(on accountIDs: Set<UUID>) -> CalendarDay? {
        blocks.lazy.map(\.movement)
            .filter { accountIDs.contains($0.accountID) && $0.mergedInto == nil }
            .map(\.date).max()
    }

    /// What "Conferma tutti" would confirm: the new ones, not those to look at again.
    var confirmable: [MovementBlock] { Inbox.confirmable(in: shown) }

    /// What the Inbox asks of me: movements to look at and suggestions to answer.
    var inboxCount: Int { inbox.count + suggestions.count }

    /// Follows the store: every pull and every edit shows at once. Runs while the view is on
    /// screen (SwiftUI cancels it when the view goes away).
    func observe() async {
        do {
            for try await blocks in store.movementBlockUpdates() {
                self.blocks = blocks
                advances = Advances(blocks)
                pendingEdits = (try? store.pendingEditCount()) ?? 0
                hasLoaded = true
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura dell'archivio locale non riuscita."
        }
    }

    /// Follows the suggestions: they change with every pull and every answer.
    func observeSuggestions() async {
        do {
            for try await suggestions in store.suggestionUpdates() {
                self.suggestions = suggestions
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura dei suggerimenti non riuscita."
        }
    }

    /// Follows the people I named: they change with every pull and every new name.
    func observePeople() async {
        do {
            for try await people in store.peopleUpdates() {
                self.people = people
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura delle persone non riuscita."
        }
    }

    func person(_ id: UUID) -> Person? {
        people.first { $0.id == id }
    }

    /// The suggestions about this movement or one of its splits.
    func suggestions(for block: MovementBlock) -> [Suggestion] {
        suggestions.filter { $0.involves(block) }
    }

    /// The movements a suggestion is about (for a refund, the one with the expense split).
    func blocks(of suggestion: Suggestion) -> [MovementBlock] {
        Suggestions.blocks(of: suggestion, in: blocks)
    }

    /// Yes: the merge or the link happens here at once, then reaches the server.
    func accept(_ suggestion: Suggestion) {
        edit { try store.accept(suggestion) }
    }

    /// No: the suggestion goes away, here and on the other devices.
    func dismiss(_ suggestion: Suggestion) {
        edit { try store.dismiss(suggestion) }
    }

    /// Separate: the two movements come back, mine with my meaning, the bank's in the Inbox,
    /// and the app never merges them again.
    func unmerge(_ id: UUID) {
        edit { try store.unmerge(id) }
    }

    /// The other half of the transfer `id` is linked to, when the link can be undone.
    func linkedHalf(of id: UUID) -> MovementBlock? {
        block(id: id).flatMap { Unlink.otherHalf(of: $0, in: blocks) }
    }

    /// Unlinks two halves linked by mistake: both go back to the Inbox, not classified.
    func unlink(_ id: UUID) {
        edit { try store.unlink(id) }
    }

    /// Sends this device's edits and downloads what changed on the server.
    func syncNow() async {
        var problems = await syncProblems(engine)
        if !problems.contains(.offline) { problems += await consentProblems() }
        finishSync(problems)
    }

    /// When the last sync reached the server. Nil until one does.
    private var lastSyncedAt: Date?

    /// The app is back in front: sync, unless it did a moment ago (pulling down Control Center
    /// makes the app inactive and active again too).
    func syncIfStale() async {
        guard !isRefreshing else { return }
        if !isOffline, let lastSyncedAt, Date.now.timeIntervalSince(lastSyncedAt) < 60 { return }
        await syncNow()
    }

    private func finishSync(_ problems: [SyncProblem]) {
        syncNotices = SyncNotices.from(problems)
        if !isOffline { lastSyncedAt = .now }
    }

    /// The banks' permissions that ran out or are about to. A sync that only misses these went
    /// fine, so a failure here says nothing more.
    private func consentProblems() async -> [SyncProblem] {
        guard let connections = try? await client.connections() else { return [] }
        return connections.compactMap(\.consentProblem)
    }

    /// True while a pull to refresh waits for the banks. The page says so: the system's spinner
    /// hides under the status bar on the tabs, which have no navigation bar.
    private(set) var isRefreshing = false

    /// Pull to refresh: ask the server to sync every active bank, then sync this device. Returns
    /// what to say once it ends, in a toast: what came, or why nothing did.
    @discardableResult
    func refresh() async -> RefreshOutcome {
        guard !isRefreshing else { return .silent }
        isRefreshing = true
        defer { isRefreshing = false }
        message = nil
        var problems: [SyncProblem] = []
        var newMovements = 0
        do {
            let connections = try await client.connections()
            problems += connections.compactMap(\.consentProblem)
            for connection in connections where connection.status == .active {
                let result = try await client.sync(connectionID: connection.id)
                newMovements += result.newMovements
                if let problem = result.problem(for: connection.institution) {
                    problems.append(problem)
                }
            }
        } catch APIError.cancelled {
            return .silent
        } catch {
            problems.append(syncProblem(for: error))
        }
        problems += await syncProblems(engine)
        finishSync(problems)
        return RefreshOutcome.from(newMovements: newMovements, problems: problems)
    }

    /// True while the last sync could not reach the server.
    var isOffline: Bool { syncNotices.contains(.offline) }

    /// Empty or blank = no title (the counterparty shows instead).
    func setTitle(_ title: String, for id: UUID) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? nil : trimmed
        guard let current = block(id: id), newTitle != current.movement.title else { return }
        edit { try store.setTitle(newTitle, movementID: id) }
    }

    func markSeen(_ id: UUID) {
        edit { try store.setReview(.seen, movementID: id) }
    }

    /// Confirm from the Inbox: seen, and what a rule said it is becomes mine.
    func confirm(_ id: UUID) {
        guard let block = block(id: id) else { return }
        undoable(
            "Confermato: \(block.movement.displayTitle)", of: [id]
        ) { try store.confirm(movementID: id) }
    }

    /// "Conferma tutti": every new movement of the Inbox in one edit, so the automations and
    /// the sync run once, not once per movement.
    func confirmAll() {
        confirmAll(confirmable.map(\.id))
    }

    /// The same for some movements only (the ones of a week).
    func confirmAll(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        undoable(
            ids.count == 1 ? "1 movimento confermato" : "\(ids.count) movimenti confermati",
            of: Set(ids), haptic: .success
        ) { try store.confirmAll(movementIDs: ids) }
    }

    /// What the movement is: its only split takes the kind and the category (or, for a
    /// transfer, the other account), and becomes the user's. A category that does not fit the
    /// kind is dropped (e.g. switching to transfer). A transfer to a manual account makes the
    /// other half appear there at once. `andSee`: it also becomes seen (from the Inbox).
    /// `remember`: makes a rule of it ("Ricordalo") and says which, so "Annulla" drops it too.
    func classify(
        _ id: UUID, as kind: SplitKind?, category: Category?, transferAccountID: UUID? = nil,
        transferAmount: Decimal? = nil, andSee: Bool = false, remember: (() -> UUID?)? = nil
    ) {
        guard let block = block(id: id) else { return }
        let fitting = category.flatMap { $0.kind == kind?.categoryKind ? $0 : nil }
        do {
            let splits = try block.classified(
                as: kind, category: fitting, transferAccountID: transferAccountID,
                transferAmount: transferAmount)
            let see = andSee && block.movement.review != .seen
            guard splits != block.splits || see || remember != nil else { return }
            undoable(
                "\(block.movement.displayTitle): \(fitting?.displayName ?? kind.label)", of: [id],
                then: remember
            ) {
                if splits != block.splits { try store.replaceSplits(splits, movementID: id) }
                if see { try store.setReview(.seen, movementID: id) }
            }
        } catch {
            fail("Questo movimento è ripartito: si classifica una parte alla volta.")
        }
    }

    /// What is left to split in the editor; nil while an amount is not a number.
    func remainder(of draft: SplitsDraft, in block: MovementBlock) -> Money? {
        guard let splits = draft.splits(of: block.movement) else { return nil }
        return try? block.movement.remainder(of: splits)
    }

    /// Saves the pieces of the split editor. True when saved; otherwise `message` says why.
    /// A transfer piece to a manual account makes (or updates) the other half there.
    func editSplits(_ draft: SplitsDraft, of block: MovementBlock, categories: CategoryTree)
        -> Bool
    {
        guard let pieces = draft.splits(of: block.movement) else {
            fail("Importo non valido: scrivi per esempio 2,50.")
            return false
        }
        let splits: [Split]
        do throws(SplitEditError) {
            splits = try block.edited(pieces, categories: categories)
        } catch {
            fail(error.message)
            return false
        }
        guard splits != block.splits else { return true }
        return edit { try store.replaceSplits(splits, movementID: block.id) }
    }

    /// A typed movement, new or edited. True when saved; otherwise `message` says why.
    func saveTyped(
        _ draft: TypedDraft, account: Account?, category: Category?, baseCurrency: String
    ) -> Bool {
        guard let account else {
            fail("Scegli un conto.")
            return false
        }
        guard let size = AccountsModel.parseAmount(draft.amount), size > 0,
            let amount = try? Money(draft.isOutflow ? -size : size, currency: account.currency)
        else {
            fail("Importo non valido: scrivi per esempio 2,50.")
            return false
        }
        let day = CalendarDay(draft.day)
        do {
            let block: MovementBlock
            if let id = draft.editing, let current = self.block(id: id) {
                var edited = try current.editedByHand(
                    account: account, date: day, amount: amount, counterparty: draft.counterparty,
                    description: current.movement.description)
                if edited.splits.count == 1 {
                    edited.splits = try edited.classified(as: draft.kind, category: category)
                }
                block = edited
            } else {
                block = try MovementBlock.typed(
                    account: account, date: day, amount: amount, baseCurrency: baseCurrency,
                    counterparty: draft.counterparty, kind: draft.kind, category: category)
            }
            return edit { try store.saveTypedMovement(block) }
        } catch let error as ManualMovementError {
            fail(error.message)
        } catch {
            fail("Modifica non salvata.")
        }
        return false
    }

    func deleteTyped(_ id: UUID) -> Bool {
        guard let block = block(id: id) else { return false }
        var held: HeldEdits?
        guard edit({ held = try store.deleteTypedMovement(id: id) }), let held else { return false }
        toasts.play(.light)
        toasts.show(
            "Eliminato: \(block.movement.displayTitle)",
            undo: ToastCenter.Undo(
                perform: { self.edit { try self.store.takeBack(held) } },
                expire: { self.edit { self.store.release(held) } }))
        return true
    }

    /// An edit of these movements' meaning, with a toast to take it back. `then` runs after it
    /// and says the rule it made. No toast when nothing changed, or when it cannot come back.
    private func undoable(
        _ text: String, of ids: Set<UUID>, haptic: ToastCenter.Haptic = .light,
        then: (() -> UUID?)? = nil, _ change: () throws -> Void
    ) {
        let before = try? store.movementBlocks()
        guard edit(change) else { return }
        let ruleID = then?()
        toasts.play(haptic)
        guard let before, let after = try? store.movementBlocks(),
            let done = MeaningChange(of: ids, before: before, after: after, ruleID: ruleID)
        else { return }
        toasts.show(
            text,
            undo: ToastCenter.Undo(perform: { self.edit { try self.store.undo(done) } }))
    }

    /// An edit of mine that was not saved, and why.
    func fail(_ reason: String) {
        message = reason
        toasts.play(.error)
    }

    /// Saves the edit locally (the screen updates at once), then tries to send it. Offline it
    /// simply waits: the next sync sends it.
    @discardableResult
    func edit(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            try store.applyAutomations()
        } catch StoreError.changedSince {
            fail("È cambiato nel frattempo: non posso annullare.")
            return false
        } catch {
            fail("Modifica non salvata.")
            return false
        }
        Task {
            let problems = await syncProblems(engine)
            // Offline the edit simply waits; once it goes through, the app is online again.
            if problems.contains(.offline) { return }
            syncNotices.removeAll { $0 == .offline }
            if case .other(let note) = problems.first { message = note }
        }
        return true
    }

}

extension BankConnection {
    /// What is wrong with the bank's permission, if anything. A pending connection has none yet.
    var consentProblem: SyncProblem? {
        guard status != .pending && status != .disconnected else { return nil }
        return switch consent {
        case .expired: .consentExpired(institution: institution)
        case .expiringSoon: .consentExpiring(institution: institution)
        case .active, nil: nil
        }
    }
}

extension SyncResult {
    /// Nil when the sync ran fine; otherwise what kept new movements from arriving.
    func problem(for institution: String) -> SyncProblem? {
        switch (outcome, block) {
        case (.success, _): nil
        case (.blocked, .consentExpired): .consentExpired(institution: institution)
        case (.blocked, .dailyLimitReached):
            .bankBlocked(institution: institution, reason: "ha finito gli aggiornamenti di oggi")
        case (.blocked, .tooSoon):
            .bankBlocked(institution: institution, reason: "è stata aggiornata un attimo fa")
        case (.blocked, nil):
            .bankBlocked(institution: institution, reason: "per ora non si aggiorna")
        case (.failed, _): .bankNotAnswering(institution: institution)
        }
    }

    /// Nil when the sync ran fine; otherwise why nothing new arrived.
    func note(for institution: String) -> String? {
        switch (outcome, block) {
        case (.success, _): nil
        case (.blocked, .dailyLimitReached): "\(institution): limite di 4 aggiornamenti al giorno."
        case (.blocked, .tooSoon): "\(institution): aggiornata da poco, riprova più tardi."
        case (.blocked, .consentExpired): "\(institution): permesso scaduto, rinnovalo."
        case (.blocked, nil): "\(institution): aggiornamento bloccato."
        case (.failed, _): "\(institution): aggiornamento fallito (\(error ?? "errore"))."
        }
    }
}

extension SplitEditError {
    var message: String {
        switch self {
        case .notEditable: "È l'altra metà di un giroconto: si cambia dal movimento da cui nasce."
        case .zeroAmount: "Una parte non può essere zero."
        case .wrongSign: "Ogni parte va nello stesso verso del movimento."
        case .categoryDoesNotFitKind: "Una categoria non va d'accordo con la sua natura."
        case .splits: "Le parti devono fare in tutto l'importo del movimento."
        case .transfer(.moreThanOne): "Solo una parte può dire verso quale conto."
        case .transfer(.sameAccount): "Un giroconto va verso un altro conto."
        case .transfer(.notATransfer): "Solo un giroconto dice verso quale conto."
        case .advance(let error): error.message
        }
    }
}

extension AdvanceError {
    var message: String {
        switch self {
        case .notOnExpense: "Solo una spesa si paga anche per altri."
        case .tooFewParts: "Dividi per almeno 2."
        case .myPartOutOfRange: "La mia parte va da zero a quanto ho pagato."
        case .allocationsNotOnRefund: "Solo un rimborso si abbina a una spesa."
        case .badAllocation: "Ogni spesa abbinata ha un importo più grande di zero."
        case .allocationsExceedRefund: "Gli importi abbinati superano il rimborso."
        case .badDebtors:
            "Ogni persona una volta sola, con una parte da zero in su (con «Non so ancora» solo il nome), e non più degli altri."
        case .sharesExceedExpected: "Le parti delle persone superano quanto mi aspetto indietro."
        case .personNotOnRefund: "Solo un rimborso dice da chi arriva."
        }
    }
}

extension ManualMovementError {
    var message: String {
        switch self {
        case .zeroAmount: "L'importo non può essere zero."
        case .wrongCurrency: "Per ora i conti a mano sono solo in euro."
        case .notEditable: "Questo movimento viene dalla banca: si cambia solo il titolo."
        case .categoryDoesNotFitKind: "La categoria non va d'accordo con la natura."
        }
    }
}
