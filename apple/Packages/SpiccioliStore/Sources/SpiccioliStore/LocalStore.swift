import Foundation
import GRDB
import SpiccioliCore
import Synchronization

/// Deletions shown on the device but not sent yet, until `release` or `takeBack`: the server
/// never brings back what it deleted, so they go out only once "Annulla" is gone.
public struct HeldEdits: Hashable, Sendable {
    let ids: [UUID]
}

/// The user's data on this device, readable and editable offline.
///
/// The tables hold what the server last sent. Edits wait in the outbox and are laid over the
/// tables when reading, so the app shows them at once; when the server refuses one (conflict,
/// rejected) it is dropped and the server's value shows again, with nothing to undo.
public final class LocalStore: Sendable {
    let writer: any DatabaseWriter
    /// The outbox rows waiting for "Annulla" to go (`HeldEdits`). In memory on purpose: if the
    /// app is closed they are sent at the next launch, the deletion is not lost.
    private let held = Mutex<Set<UUID>>([])

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Schema.migrator.migrate(writer)
    }

    /// The store in a file, e.g. in Application Support.
    public convenience init(path: String) throws {
        try self.init(writer: try DatabasePool(path: path))
    }

    /// An empty store in memory, for tests and previews.
    public static func inMemory() throws -> LocalStore {
        try LocalStore(writer: try DatabaseQueue())
    }

    // MARK: Reading: the server's data with this device's pending edits on top

    public func movementBlocks() throws -> [MovementBlock] {
        try writer.read(Self.visibleBlocks)
    }

    /// The movements now, then again after every change (a pull, an edit). For SwiftUI.
    public func movementBlockUpdates() -> some AsyncSequence<[MovementBlock], any Error> {
        ValueObservation.tracking(Self.visibleBlocks).values(in: writer)
    }

    /// Every account, archived ones included, with this device's pending edits on top.
    public func accounts() throws -> [Account] {
        try writer.read(Self.visibleAccounts)
    }

    /// The accounts now, then again after every change. For SwiftUI.
    public func accountUpdates() -> some AsyncSequence<[Account], any Error> {
        ValueObservation.tracking(Self.visibleAccounts).values(in: writer)
    }

    /// Each account's balance now (rule 4), where one can be known.
    public func balances() throws -> [UUID: Money] {
        try writer.read(Self.visibleBalances)
    }

    /// The balances now, then again after every change. For SwiftUI.
    public func balanceUpdates() -> some AsyncSequence<[UUID: Money], any Error> {
        ValueObservation.tracking(Self.visibleBalances).values(in: writer)
    }

    /// When each account's balance was last seen (the bank's, or my count), where it ever was.
    public func balanceDates() throws -> [UUID: Date] {
        try writer.read(Self.visibleBalanceDates)
    }

    /// The balance dates now, then again after every change. For SwiftUI.
    public func balanceDateUpdates() -> some AsyncSequence<[UUID: Date], any Error> {
        ValueObservation.tracking(Self.visibleBalanceDates).values(in: writer)
    }

    /// Every category, archived ones included, with this device's pending edits on top.
    public func categories() throws -> [SpiccioliCore.Category] {
        try writer.read(Self.visibleCategories)
    }

    /// The categories now, then again after every change. For SwiftUI.
    public func categoryUpdates() -> some AsyncSequence<[SpiccioliCore.Category], any Error> {
        ValueObservation.tracking(Self.visibleCategories).values(in: writer)
    }

    /// Everyone I named, by name, with this device's pending edits on top.
    public func people() throws -> [Person] {
        try writer.read(Self.visiblePeople)
    }

    /// The people now, then again after every change. For SwiftUI.
    public func peopleUpdates() -> some AsyncSequence<[Person], any Error> {
        ValueObservation.tracking(Self.visiblePeople).values(in: writer)
    }

    /// A new person with this name (trimmed), saved now and sent at the next sync.
    @discardableResult
    public func addPerson(named name: String) throws -> Person {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw StoreError.nameRequired }
        let person = Person(id: UUID.v7(), name: trimmed)
        try writer.write { db in
            try Outbox.enqueue(.upsertPerson(id: UUID.v7(), person: person), db)
        }
        return person
    }

    /// Every event in the order of the list (`Events.sorted`), with this device's pending
    /// edits on top.
    public func events() throws -> [Event] {
        try writer.read(Self.visibleEvents)
    }

    /// The events now, then again after every change. For SwiftUI.
    public func eventUpdates() -> some AsyncSequence<[Event], any Error> {
        ValueObservation.tracking(Self.visibleEvents).values(in: writer)
    }

    /// A new event, saved now and sent at the next sync.
    @discardableResult
    public func createEvent(
        named name: String, startDate: CalendarDay? = nil, endDate: CalendarDay? = nil
    ) throws -> Event {
        let event = Event(id: UUID.v7(), name: name, startDate: startDate, endDate: endDate)
        return try writer.write { db in try Self.enqueueEvent(event, db) }
    }

    /// The new value of an event (rename, new dates, archive or restore).
    public func updateEvent(_ event: Event) throws {
        try writer.write { db in
            guard try Self.visibleEvents(db).contains(where: { $0.id == event.id }) else {
                throw StoreError.eventNotFound
            }
            try Self.enqueueEvent(event, db)
        }
    }

    /// Checked like the server does: a name (trimmed), and no end before the start.
    @discardableResult
    private static func enqueueEvent(_ event: Event, _ db: Database) throws -> Event {
        var event = event
        event.name = event.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !event.name.isEmpty else { throw StoreError.nameRequired }
        if let start = event.startDate, let end = event.endDate, end < start {
            throw StoreError.invalidDates
        }
        try Outbox.enqueue(.upsertEvent(id: UUID.v7(), event: event), db)
        return event
    }

    /// The rules in the order they are tried, with this device's pending edits on top.
    public func rules() throws -> [Rule] {
        try writer.read(Self.visibleRules)
    }

    /// The rules now, then again after every change. For SwiftUI.
    public func ruleUpdates() -> some AsyncSequence<[Rule], any Error> {
        ValueObservation.tracking(Self.visibleRules).values(in: writer)
    }

    /// What to ask me about now (rule 7): suggestions I have not said no to.
    public func suggestions() throws -> [Suggestion] {
        try writer.read(Self.visibleSuggestions)
    }

    /// The suggestions now, then again after every change. For SwiftUI.
    public func suggestionUpdates() -> some AsyncSequence<[Suggestion], any Error> {
        ValueObservation.tracking(Self.visibleSuggestions).values(in: writer)
    }

    /// The first payment day the app shows ("Traccio da…"), with this device's pending edit on
    /// top; `.always` until one is set.
    public func trackingWindow() throws -> TrackingWindow {
        try writer.read(Self.visibleTrackingWindow)
    }

    /// The tracking window now, then again after every change. For SwiftUI.
    public func trackingWindowUpdates() -> some AsyncSequence<TrackingWindow, any Error> {
        ValueObservation.tracking(Self.visibleTrackingWindow).removeDuplicates().values(in: writer)
    }

    /// The first payment day to show (nil = every movement), saved now and sent at the next
    /// sync to every device. Nothing is deleted: the movements before it are only hidden.
    public func setTrackingStart(_ day: CalendarDay?) throws {
        try writer.write { db in
            try Outbox.enqueue(.setTrackingStart(id: UUID.v7(), day: day), db)
        }
    }

    static func visibleTrackingWindow(_ db: Database) throws -> TrackingWindow {
        var window = try Preferences.fetchOne(db)?.trackingWindow ?? .always
        for case .setTrackingStart(_, let day) in try Outbox.all(db) {
            window = TrackingWindow(start: day)
        }
        return window
    }

    /// The cards of the Home with this device's pending edit on top; nil = the app's own choice.
    public func homeCards() throws -> [String]? {
        try writer.read(Self.visibleHomeCards)
    }

    /// The Home's cards now, then again after every change. For SwiftUI.
    public func homeCardsUpdates() -> some AsyncSequence<[String]?, any Error> {
        ValueObservation.tracking(Self.visibleHomeCards).removeDuplicates().values(in: writer)
    }

    /// The cards of the Home in order (nil = the app's own choice), saved now and sent at the
    /// next sync to every device.
    public func setHomeCards(_ cards: [String]?) throws {
        try writer.write { db in
            try Outbox.enqueue(.setHomeCards(id: UUID.v7(), cards: cards), db)
        }
    }

    static func visibleHomeCards(_ db: Database) throws -> [String]? {
        var cards = try Preferences.fetchOne(db)?.homeCards
        for case .setHomeCards(_, let edited) in try Outbox.all(db) { cards = edited }
        return cards
    }

    /// Edits not on the server yet.
    public func pendingEditCount() throws -> Int {
        try writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM outbox") ?? 0 }
    }

    /// Newest payment first. Typed movements not sent yet are in; deleted and merged ones out.
    static func visibleBlocks(_ db: Database) throws -> [MovementBlock] {
        var blocks = Dictionary(
            uniqueKeysWithValues: try MovementBlock.fetchAll(db).map { ($0.id, $0) })
        for mutation in try Outbox.all(db) {
            switch mutation {
            case .upsertManualMovement(_, let whole, _), .upsertGeneratedMovement(_, let whole, _):
                blocks[whole.id] = blocks[whole.id]?.applying(mutation) ?? whole
            case .deleteMovement(_, let movementID):
                blocks[movementID] = nil
            case .deleteEvent:
                blocks = blocks.mapValues { $0.applying(mutation) }
            case .linkTransfer(_, let a, let b), .unlinkTransfer(_, let a, let b):
                blocks[a] = blocks[a]?.applying(mutation)
                blocks[b] = blocks[b]?.applying(mutation)
            case .mergeMovements(_, let survivorID, let mergedID):
                guard let survivor = blocks[survivorID], let merged = blocks[mergedID] else {
                    continue
                }
                blocks[survivorID] = Reconciliation.merged(survivor: survivor, other: merged)
                blocks[mergedID] = merged.applying(mutation)
            case .unmergeMovements(_, let survivor, let merged, _):
                for whole in [survivor, merged] {  // the merged one is not in the tables
                    blocks[whole.id] = blocks[whole.id]?.applying(mutation) ?? whole
                }
            default:
                guard let movementID = mutation.movementID, let block = blocks[movementID] else {
                    continue
                }
                blocks[movementID] = block.applying(mutation)
            }
        }
        return blocks.values.filter { $0.movement.mergedInto == nil }.sorted {
            ($0.movement.date, $0.id.uuidString) > ($1.movement.date, $1.id.uuidString)
        }
    }

    /// The "no"s from the server and the ones waiting to be sent.
    static func visibleDismissals(_ db: Database) throws -> [DismissedSuggestion] {
        var dismissed = try DismissedSuggestion.fetchAll(db)
        for case .dismissSuggestion(_, let no) in try Outbox.all(db) { dismissed.append(no) }
        return dismissed
    }

    /// Shown when at least one of its movements is tracked: a December refund of a November
    /// dinner is still asked, a pair all before the start is not.
    static func visibleSuggestions(_ db: Database) throws -> [Suggestion] {
        let blocks = try visibleBlocks(db)
        let suggestions = Suggestions.suggestions(
            for: blocks, dismissed: try visibleDismissals(db), accounts: try visibleAccounts(db))
        return try visibleTrackingWindow(db).shown(suggestions, in: blocks)
    }

    static func visibleAccounts(_ db: Database) throws -> [Account] {
        var accounts = try Account.fetchAll(db)
        for mutation in try Outbox.all(db) {
            switch mutation {
            case .upsertAccount(_, let account):
                accounts.removeAll { $0.id == account.id }
                accounts.append(account)
            case .renameAccount(_, let accountID, let name):
                if let i = accounts.firstIndex(where: { $0.id == accountID }) {
                    accounts[i].name = name
                }
            default:
                continue
            }
        }
        return accounts.sorted {
            ($0.feed.order, $0.name ?? $0.key ?? "", $0.id.uuidString)
                < ($1.feed.order, $1.name ?? $1.key ?? "", $1.id.uuidString)
        }
    }

    static func visibleSnapshots(_ db: Database) throws -> [BalanceSnapshot] {
        var snapshots = try BalanceSnapshot.fetchAll(db)
        for case .addBalanceSnapshot(_, let snapshot) in try Outbox.all(db) {
            snapshots.append(snapshot)
        }
        return snapshots
    }

    static func visibleBalances(_ db: Database) throws -> [UUID: Money] {
        let snapshots = try visibleSnapshots(db)
        let movements = try visibleBlocks(db).map(\.movement)
        var balances: [UUID: Money] = [:]
        for account in try visibleAccounts(db) {
            balances[account.id] = Balances.balance(
                of: account, snapshots: snapshots, movements: movements)
        }
        return balances
    }

    static func visibleBalanceDates(_ db: Database) throws -> [UUID: Date] {
        let snapshots = try visibleSnapshots(db)
        var dates: [UUID: Date] = [:]
        for account in try visibleAccounts(db) {
            dates[account.id] = Balances.lastObserved(of: account, snapshots: snapshots)
        }
        return dates
    }

    static func visibleCategories(_ db: Database) throws -> [Category] {
        var categories = try Category.fetchAll(db)
        for case .upsertCategory(_, let category) in try Outbox.all(db) {
            if let position = categories.firstIndex(where: { $0.id == category.id }) {
                categories[position] = category
            } else {
                categories.append(category)
            }
        }
        return categories
    }

    static func visiblePeople(_ db: Database) throws -> [Person] {
        var people = try Person.fetchAll(db)
        for case .upsertPerson(_, let person) in try Outbox.all(db) {
            if let position = people.firstIndex(where: { $0.id == person.id }) {
                people[position] = person
            } else {
                people.append(person)
            }
        }
        return people
    }

    static func visibleEvents(_ db: Database) throws -> [Event] {
        var events = try Event.fetchAll(db)
        for mutation in try Outbox.all(db) {
            switch mutation {
            case .upsertEvent(_, let event):
                if let position = events.firstIndex(where: { $0.id == event.id }) {
                    events[position] = event
                } else {
                    events.append(event)
                }
            case .deleteEvent(_, let eventID):
                events.removeAll { $0.id == eventID }
            default:
                continue
            }
        }
        return Events.sorted(events)
    }

    static func visibleRules(_ db: Database) throws -> [Rule] {
        var rules = try Rule.fetchAll(db)
        for mutation in try Outbox.all(db) {
            switch mutation {
            case .upsertRule(_, let rule):
                rules.removeAll { $0.id == rule.id }
                rules.append(rule)
            case .deleteRule(_, let ruleID):
                rules.removeAll { $0.id == ruleID }
            default:
                continue
            }
        }
        return rules.sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
    }

    // MARK: Editing: works offline, reaches the server at the next sync

    public func setTitle(_ title: String?, movementID: UUID) throws {
        try enqueue(.setTitle(id: UUID.v7(), movementID: movementID, title: title))
    }

    public func setReview(_ review: Review, movementID: UUID) throws {
        try enqueue(.setReview(id: UUID.v7(), movementID: movementID, review: review))
    }

    /// Confirm from the Inbox: seen, and a meaning a rule gave becomes mine (`confirmed`). A typed
    /// movement travels whole, facts and splits together, like any edit of it.
    public func confirm(movementID: UUID) throws {
        try confirmAll(movementIDs: [movementID])
    }

    /// "Conferma tutti": each movement as `confirm` does, all queued together. One unknown
    /// movement and none is confirmed.
    public func confirmAll(movementIDs: [UUID]) throws {
        try writer.write { db in
            let visible = try Self.visibleBlocks(db)
            for movementID in movementIDs {
                guard let block = visible.first(where: { $0.id == movementID }) else {
                    throw StoreError.movementNotFound
                }
                try Self.confirm(block, db)
            }
        }
    }

    /// "Annulla" on a confirm or a category: a new edit that puts the meaning back, whether the
    /// first one is still waiting or already on the server. The rule "Ricordalo" made goes
    /// first, or it would classify again what is put back. A movement changed since (here or on
    /// another device) is left as it is; if every one was, nothing is done (`changedSince`).
    public func undo(_ change: MeaningChange) throws {
        try writer.write { db in
            if let ruleID = change.ruleID,
                try Self.visibleRules(db).contains(where: { $0.id == ruleID })
            {
                try Outbox.enqueue(.deleteRule(id: UUID.v7(), ruleID: ruleID), db)
            }
            let visible = Dictionary(
                uniqueKeysWithValues: try Self.visibleBlocks(db).map { ($0.id, $0) })
            typealias Untouched = (block: MovementBlock, meaning: MeaningChange.Meaning)
            let untouched = change.steps.compactMap { step -> Untouched? in
                guard let block = visible[step.movementID],
                    MeaningChange.Meaning(of: block).isSame(as: step.after)
                else { return nil }
                return (block, step.before)
            }
            guard !untouched.isEmpty || change.steps.isEmpty else { throw StoreError.changedSince }
            for (block, meaning) in untouched { try Self.put(meaning, on: block, db) }
            try Self.applyTransfers(db)
        }
    }

    private static func put(
        _ meaning: MeaningChange.Meaning, on block: MovementBlock, _ db: Database
    ) throws {
        if meaning.splits != block.splits {
            try replaceSplits(meaning.splits, movementID: block.id, db)
        }
        guard meaning.review != block.movement.review else { return }
        // The review of a typed movement the server never saw travels with nothing: it is born
        // seen there. On the device it is part of the block.
        if try Outbox.isNewTypedMovement(block.id, db) {
            var whole = block
            whole.splits = meaning.splits
            whole.movement.review = meaning.review
            try saveTypedMovement(whole, db)
        } else {
            try Outbox.enqueue(
                .setReview(id: UUID.v7(), movementID: block.id, review: meaning.review), db)
        }
    }

    private static func confirm(_ block: MovementBlock, _ db: Database) throws {
        let mutations = block.confirmed(newID: { UUID.v7() })
        if block.isEditableByHand {
            guard !mutations.isEmpty else { return }
            return try saveTypedMovement(mutations.reduce(block) { $0.applying($1) }, db)
        }
        for mutation in mutations { try Outbox.enqueue(mutation, db) }
    }

    /// The whole block: splits left out are removed. They must add up to the amount (rule 1),
    /// each category must exist and fit its split's kind, and a transfer may name one existing
    /// account (`checkTransferAccounts`). On a typed movement the block travels with its facts
    /// (`saveTypedMovement`). A generated half follows its transfer: change that instead.
    public func replaceSplits(_ splits: [Split], movementID: UUID) throws {
        try writer.write { db in try Self.replaceSplits(splits, movementID: movementID, db) }
    }

    private static func replaceSplits(_ splits: [Split], movementID: UUID, _ db: Database) throws {
        let visible = try visibleBlocks(db).first { $0.id == movementID }
        do throws(AdvanceError) {
            try visible?.movement.checkAdvances(splits)
        } catch {
            throw StoreError.invalidAdvance(error)
        }
        if var typed = visible, typed.isEditableByHand {
            typed.splits = splits
            return try saveTypedMovement(typed, db)
        }
        if visible?.movement.origin == .generated {
            throw StoreError.invalidManualMovement(.notEditable)
        }
        guard let block = try MovementBlock.fetchOne(db, id: movementID),
            let base = try Outbox.splitsBase(movementID: movementID, db)
        else { throw StoreError.movementNotFound }
        do throws(SplitsError) {
            try block.movement.checkSplits(splits)
        } catch {
            throw StoreError.invalidSplits(error)
        }
        try checkCategories(of: splits, db)
        try checkEvents(of: splits, db)
        try checkTransfers(of: splits, on: block.movement, db)
        try Outbox.enqueue(
            .replaceSplits(
                id: UUID.v7(), movementID: movementID, baseSplitsVersion: base, splits: splits),
            db)
        try applyTransfers(db)
    }

    private static func checkTransfers(of splits: [Split], on movement: Movement, _ db: Database)
        throws
    {
        do throws(TransferError) {
            try movement.checkTransferAccounts(splits)
        } catch {
            throw StoreError.invalidTransfer(error)
        }
        let accounts = Set(try visibleAccounts(db).map(\.id))
        guard splits.compactMap(\.transferAccountID).allSatisfy(accounts.contains) else {
            throw StoreError.accountNotFound
        }
    }

    private static func checkCategories(of splits: [Split], _ db: Database) throws {
        let tree = CategoryTree(try visibleCategories(db))
        for split in splits {
            let category = try split.categoryID.map { id in
                guard let category = tree[id] else { throw StoreError.categoryNotFound }
                return category
            }
            do throws(ClassificationError) {
                try split.checkCategory(category)
            } catch {
                throw StoreError.invalidClassification(error)
            }
        }
    }

    /// Each event must exist, archived or not: a split that has an archived one keeps it.
    private static func checkEvents(of splits: [Split], _ db: Database) throws {
        let wanted = Set(splits.compactMap(\.eventID))
        guard !wanted.isEmpty else { return }
        let known = Set(try visibleEvents(db).map(\.id))
        guard wanted.isSubset(of: known) else { throw StoreError.eventNotFound }
    }

    // MARK: Movements I type, manual accounts, counting the cash

    /// A typed movement, new or changed (`MovementBlock.typed`, `editedByHand`), with its splits.
    public func saveTypedMovement(_ block: MovementBlock) throws {
        try writer.write { db in try Self.saveTypedMovement(block, db) }
    }

    private static func saveTypedMovement(_ block: MovementBlock, _ db: Database) throws {
        guard block.isEditableByHand else {
            throw StoreError.invalidManualMovement(.notEditable)
        }
        guard try visibleAccounts(db).contains(where: { $0.id == block.movement.accountID })
        else { throw StoreError.accountNotFound }
        do throws(SplitsError) {
            try block.movement.checkSplits(block.splits)
        } catch {
            throw StoreError.invalidSplits(error)
        }
        try checkCategories(of: block.splits, db)
        try checkEvents(of: block.splits, db)
        try checkTransfers(of: block.splits, on: block.movement, db)
        let base = try Outbox.splitsBase(movementID: block.id, db) ?? 0
        try Outbox.enqueue(
            .upsertManualMovement(id: UUID.v7(), block: block, baseSplitsVersion: base), db)
        try applyTransfers(db)
    }

    /// Only a typed movement: it goes away here at once, and from the server once `release`d.
    /// One the server never saw is deleted there too, after being created: its creation may be
    /// on its way right now.
    public func deleteTypedMovement(id: UUID) throws -> HeldEdits {
        try holding { db in
            guard let block = try Self.visibleBlocks(db).first(where: { $0.id == id }) else {
                throw StoreError.movementNotFound
            }
            guard block.isEditableByHand else {
                throw StoreError.invalidManualMovement(.notEditable)
            }
            try Outbox.enqueue(.deleteMovement(id: UUID.v7(), movementID: id), db)
            try Self.applyTransfers(db)
        }
    }

    // MARK: Deletions that "Annulla" can still take back

    /// Runs `change` and holds back what it queued: shown on the device, not sent yet. The ids
    /// are held before the transaction ends, so no sync can read the rows in between.
    private func holding(_ change: (Database) throws -> Void) throws -> HeldEdits {
        try writer.write { db in
            let last = try Outbox.lastSequence(db)
            try change(db)
            let ids = try Outbox.ids(after: last, db)
            held.withLock { $0.formUnion(ids) }
            return HeldEdits(ids: ids)
        }
    }

    /// Time is up: the next sync sends them.
    public func release(_ edits: HeldEdits) {
        held.withLock { $0.subtract(edits.ids) }
    }

    /// "Annulla": they leave the outbox, as if never made (a generated half that went away with
    /// its movement comes back).
    public func takeBack(_ edits: HeldEdits) throws {
        try writer.write { db in
            for id in edits.ids { try Outbox.remove(id: id, db) }
            try Self.applyTransfers(db)
        }
        release(edits)
    }

    /// A generated half only this device knows simply leaves the outbox; the server deletes
    /// others.
    private static func delete(movementID id: UUID, _ db: Database) throws {
        if try Outbox.isNewTypedMovement(id, db) {
            try Outbox.removeAll(movementID: id, db)
        } else {
            try Outbox.enqueue(.deleteMovement(id: UUID.v7(), movementID: id), db)
        }
    }

    /// A manual account, new or changed: a name (or the key of one the server made) and a
    /// type that never changes. Only cash can be left untracked.
    public func saveAccount(_ account: Account) throws {
        try writer.write { db in
            var account = account
            account.name = Category.cleanName(account.name)
            let current = try Self.visibleAccounts(db).first { $0.id == account.id }
            guard account.isManual, account.name != nil || current?.key != nil,
                current == nil || current?.type == account.type,
                account.isTracked || account.type == .cash
            else { throw StoreError.invalidAccount }
            try Outbox.enqueue(.upsertAccount(id: UUID.v7(), account: account), db)
        }
    }

    /// Any account's name, bank and Satispay ones too: blank = the default name.
    public func renameAccount(_ accountID: UUID, to name: String?) throws {
        try writer.write { db in
            guard try Self.visibleAccounts(db).contains(where: { $0.id == accountID }) else {
                throw StoreError.invalidAccount
            }
            let name = Category.cleanName(name)
            try Outbox.enqueue(.renameAccount(id: UUID.v7(), accountID: accountID, name: name), db)
        }
    }

    /// A new manual account in `currency` (the base currency).
    @discardableResult
    public func createAccount(name: String, type: AccountType, currency: String) throws
        -> Account
    {
        let account = Account(
            id: UUID.v7(), connectionID: nil, name: name, type: type, feed: .manual,
            currency: currency)
        try saveAccount(account)
        return account
    }

    /// "Conta i contanti": what I counted becomes the balance, the gap a typed movement unless
    /// `recordDifference` is false (I only correct the balance).
    public func countCash(
        accountID: UUID, counted: Money, baseCurrency: String, recordDifference: Bool = true,
        now: Date = Date()
    ) throws {
        try writer.write { db in
            guard let account = try Self.visibleAccounts(db).first(where: { $0.id == accountID })
            else { throw StoreError.accountNotFound }
            let expected = try Self.visibleBalances(db)[accountID]
            let count: CashCount
            do throws(ManualMovementError) {
                count = try CashCount(
                    account: account, counted: counted, expected: expected,
                    baseCurrency: baseCurrency, recordDifference: recordDifference, now: now,
                    today: CalendarDay(now))
            } catch {
                throw StoreError.invalidManualMovement(error)
            }
            if let difference = count.difference {
                try Outbox.enqueue(
                    .upsertManualMovement(id: UUID.v7(), block: difference, baseSplitsVersion: 0),
                    db)
            }
            try Outbox.enqueue(.addBalanceSnapshot(id: UUID.v7(), snapshot: count.snapshot), db)
        }
    }

    /// A new category, placed after its siblings. Returns it as it will be sent.
    @discardableResult
    public func createCategory(name: String, kind: CategoryKind, parentID: UUID?) throws
        -> SpiccioliCore.Category
    {
        try writer.write { db in
            let current = try Self.visibleCategories(db)
            let category = Category(
                id: UUID.v7(), parentID: parentID, kind: kind, key: nil,
                name: Category.cleanName(name),
                position: CategoryTree(current).nextPosition(under: parentID, kind: kind),
                archivedAt: nil)
            try Self.enqueueCategory(category, among: current, db)
            return category
        }
    }

    /// The new value of a category (rename, move, reorder, archive or restore).
    public func updateCategory(_ category: SpiccioliCore.Category) throws {
        try updateCategories([category])
    }

    /// Several categories in one write (a drag and drop moves many): the screen sees them change
    /// together, never a half-done order. One that cannot be saved saves none.
    public func updateCategories(_ categories: [SpiccioliCore.Category]) throws {
        try writer.write { db in
            let current = try Self.visibleCategories(db)
            for category in categories {
                guard current.contains(where: { $0.id == category.id }) else {
                    throw StoreError.categoryNotFound
                }
                var category = category
                category.name = Category.cleanName(category.name)
                try Self.enqueueCategory(category, among: current, db)
            }
        }
    }

    private static func enqueueCategory(
        _ category: Category, among current: [Category], _ db: Database
    ) throws {
        do throws(CategoryError) {
            try category.check(among: current)
        } catch {
            throw StoreError.invalidCategory(error)
        }
        try Outbox.enqueue(.upsertCategory(id: UUID.v7(), category: category), db)
    }

    /// A new rule or the new value of one. Checked like the server does, plus the category
    /// fitting the kind.
    public func saveRule(_ rule: Rule) throws {
        try saveRules([rule])
    }

    /// Several rules in one write (a drag and drop moves many, a new rule may push others down):
    /// the screen sees them change together, never a half-done order. One that cannot be saved
    /// saves none.
    public func saveRules(_ rules: [Rule]) throws {
        try writer.write { db in
            let tree = CategoryTree(try Self.visibleCategories(db))
            for rule in rules {
                var rule = rule
                rule.text = Rule.cleanText(rule.text)
                let category = try rule.categoryID.map { id in
                    guard let category = tree[id] else { throw StoreError.categoryNotFound }
                    return category
                }
                do throws(RuleError) {
                    try rule.check(category: category)
                } catch {
                    throw StoreError.invalidRule(error)
                }
                try Outbox.enqueue(.upsertRule(id: UUID.v7(), rule: rule), db)
            }
        }
    }

    /// The event goes away; the splits that have it stay, without an event.
    public func deleteEvent(id: UUID) throws -> HeldEdits {
        try holding { db in
            guard try Self.visibleEvents(db).contains(where: { $0.id == id }) else {
                throw StoreError.eventNotFound
            }
            try Outbox.enqueue(.deleteEvent(id: UUID.v7(), eventID: id), db)
        }
    }

    public func deleteRule(id: UUID) throws -> HeldEdits {
        try holding { db in
            guard try Self.visibleRules(db).contains(where: { $0.id == id }) else {
                throw StoreError.ruleNotFound
            }
            try Outbox.enqueue(.deleteRule(id: UUID.v7(), ruleID: id), db)
        }
    }

    /// Where a new rule goes: after the others, so it does not take over older ones.
    public func nextRulePosition() throws -> Int {
        try (rules().map(\.position).max() ?? -1) + 1
    }

    /// Yes to a suggestion: the edits it suggests (a merge, two linked transfer halves, the card
    /// paying PayPal), queued together. A half on Cash or PayPal follows at once, as after any
    /// edit of splits.
    public func accept(_ suggestion: Suggestion) throws {
        try writer.write { db in
            guard
                let mutations = Suggestions.accept(
                    suggestion, in: try Self.visibleBlocks(db), people: try Self.visiblePeople(db),
                    accounts: try Self.visibleAccounts(db), newID: { UUID.v7() })
            else { throw StoreError.movementNotFound }
            for mutation in mutations { try Outbox.enqueue(mutation, db) }
            try Self.applyTransfers(db)
        }
    }

    /// Separates a movement from the one merged into it (`Unmerge`): both show at once, the
    /// bank's in the Inbox, and the pair never merges again. A half on Cash follows, as after
    /// any edit of splits.
    public func unmerge(_ movementID: UUID) throws {
        try writer.write { db in
            guard let survivor = try Self.visibleBlocks(db).first(where: { $0.id == movementID }),
                let mutations = Unmerge.mutations(separating: survivor, newID: { UUID.v7() })
            else { throw StoreError.movementNotFound }
            for mutation in mutations { try Outbox.enqueue(mutation, db) }
            try Self.applyTransfers(db)
        }
    }

    /// Unlinks a movement from the other half of its transfer (`Unlink`): both show unlinked at
    /// once, back in the Inbox with their transfer splits not classified, and the pair is never
    /// suggested again.
    public func unlink(_ movementID: UUID) throws {
        try writer.write { db in
            let blocks = try Self.visibleBlocks(db)
            guard let block = blocks.first(where: { $0.id == movementID }),
                let mutations = Unlink.mutations(unlinking: block, in: blocks, newID: { UUID.v7() })
            else { throw StoreError.movementNotFound }
            for mutation in mutations { try Outbox.enqueue(mutation, db) }
            try Self.applyTransfers(db)
        }
    }

    /// No to a suggestion: it goes away here at once, and on the other device after the sync.
    public func dismiss(_ suggestion: Suggestion) throws {
        try writer.write { db in
            try Outbox.enqueue(Suggestions.dismiss(suggestion, newID: { UUID.v7() }), db)
        }
    }

    /// The expenses that may belong to an event, paid in its days (`EventSuggestions`), newest
    /// first. Asked only in the event's detail, not in the Inbox. A "no" goes through `dismiss`.
    public func eventSuggestions(
        for eventID: UUID, today: CalendarDay = CalendarDay(Date())
    ) throws -> [Suggestion] {
        try writer.read { db in try Self.visibleEventSuggestions(for: eventID, today: today, db) }
    }

    /// The event's suggestions now, then again after every change. For SwiftUI.
    public func eventSuggestionUpdates(
        for eventID: UUID, today: CalendarDay = CalendarDay(Date())
    ) -> some AsyncSequence<[Suggestion], any Error> {
        ValueObservation.tracking { db in
            try Self.visibleEventSuggestions(for: eventID, today: today, db)
        }
        .values(in: writer)
    }

    static func visibleEventSuggestions(
        for eventID: UUID, today: CalendarDay, _ db: Database
    ) throws -> [Suggestion] {
        guard let event = try visibleEvents(db).first(where: { $0.id == eventID }) else {
            return []
        }
        return EventSuggestions.candidates(
            for: event, in: try visibleTrackingWindow(db).shown(visibleBlocks(db)),
            dismissed: try visibleDismissals(db), today: today)
    }

    /// Yes to an event suggestion: the event goes on the movement's free expense splits, saved
    /// like any edit of splits (`replaceSplits`), so a typed movement travels with its facts.
    public func acceptEventSuggestion(_ suggestion: Suggestion) throws {
        let (blocks, categories) = try writer.read { db in
            (try Self.visibleBlocks(db), CategoryTree(try Self.visibleCategories(db)))
        }
        guard
            case .replaceSplits(_, let movementID, _, let splits) = EventSuggestions.accept(
                suggestion, in: blocks, categories: categories, newID: { UUID.v7() })
        else { throw StoreError.movementNotFound }
        try replaceSplits(splits, movementID: movementID)
    }

    /// The payments in another currency that may be a trip (`TripSuggestions`), the most recent
    /// first. Asked in the summary; a yes creates an event with `createEvent`.
    public func tripSuggestions(
        baseCurrency: String, today: CalendarDay = CalendarDay(Date())
    ) throws -> [TripProposal] {
        try writer.read { db in
            try Self.visibleTripSuggestions(baseCurrency: baseCurrency, today: today, db)
        }
    }

    /// The trips to propose now, then again after every change. For SwiftUI.
    public func tripSuggestionUpdates(
        baseCurrency: String, today: CalendarDay = CalendarDay(Date())
    ) -> some AsyncSequence<[TripProposal], any Error> {
        ValueObservation.tracking { db in
            try Self.visibleTripSuggestions(baseCurrency: baseCurrency, today: today, db)
        }
        .values(in: writer)
    }

    static func visibleTripSuggestions(
        baseCurrency: String, today: CalendarDay, _ db: Database
    ) throws -> [TripProposal] {
        TripSuggestions.candidates(
            in: try visibleTrackingWindow(db).shown(visibleBlocks(db)),
            events: try visibleEvents(db), baseCurrency: baseCurrency,
            dismissed: try visibleDismissals(db), today: today)
    }

    /// No to a trip: one "no" per two consecutive payments, queued together, so the group
    /// breaks here at once and on the other device after the sync.
    public func dismissTrip(_ proposal: TripProposal) throws {
        try writer.write { db in
            for no in TripSuggestions.dismissals(of: proposal) {
                try Outbox.enqueue(Suggestions.dismiss(no, newID: { UUID.v7() }), db)
            }
        }
    }

    /// Runs the automatisms over the movements as this device sees them and queues what they
    /// change: first merging typed movements with the bank's rows (Level 2), then the rules,
    /// then the generated halves of transfers.
    /// Safe to call any time: when nothing is left to do it queues nothing. Returns how many
    /// edits it queued.
    @discardableResult
    public func applyAutomations() throws -> Int {
        try writer.write { db in
            let merges = Reconciliation.mutations(
                for: try Self.visibleBlocks(db), dismissed: try Self.visibleDismissals(db),
                newID: { UUID.v7() })
            for mutation in merges { try Outbox.enqueue(mutation, db) }
            let rules = try Self.applyRules(db)
            return merges.count + rules + (try Self.applyTransfers(db))
        }
    }

    /// The rules only. Returns how many edits it queued.
    @discardableResult
    public func applyRules() throws -> Int {
        try writer.write(Self.applyRules)
    }

    private static func applyRules(_ db: Database) throws -> Int {
        let accounts = try visibleAccounts(db)
        let engine = RuleEngine(
            rules: try visibleRules(db), categories: try visibleCategories(db), accounts: accounts)
        guard !engine.rules.isEmpty else { return 0 }
        let mutations = engine.mutations(
            for: try visibleBlocks(db), accounts: accounts, newID: { UUID.v7() })
        for mutation in mutations { try Outbox.enqueue(mutation, db) }
        return mutations.count
    }

    /// Brings the generated halves in line with the transfer splits (`Transfers`). It runs
    /// after every edit of splits too, so Cash shows a withdrawal at once, even offline.
    /// Returns how many edits it queued.
    @discardableResult
    private static func applyTransfers(_ db: Database) throws -> Int {
        let mutations = Transfers.mutations(
            for: try visibleBlocks(db), accounts: try visibleAccounts(db), newID: { UUID.v7() })
        for mutation in mutations {
            if case .deleteMovement(_, let movementID) = mutation {
                try delete(movementID: movementID, db)
            } else {
                try Outbox.enqueue(mutation, db)
            }
        }
        return mutations.count
    }

    private func enqueue(_ mutation: Mutation) throws {
        try writer.write { db in
            guard let movementID = mutation.movementID,
                try MovementBlock.fetchOne(db, id: movementID) != nil
            else { throw StoreError.movementNotFound }
            try Outbox.enqueue(mutation, db)
        }
    }

    // MARK: Owner

    /// Makes the store hold `owner`'s data, before the first sync with a new device token. If it
    /// holds another user's data (another server, a server database made again) it is emptied
    /// first, outbox included, and the next sync downloads everything from version 0. A store
    /// made before owners were recorded is kept as it is. Returns whether it was emptied.
    @discardableResult
    public func prepare(forOwner owner: UUID) throws -> Bool {
        try writer.write { db in
            let current = try UUID.fetchOne(db, sql: "SELECT owner_id FROM sync_state")
            if current == owner { return false }
            let emptied = current != nil
            if emptied {
                for table in try Self.dataTables(db) {
                    try db.execute(sql: "DELETE FROM \(table.quotedDatabaseIdentifier)")
                }
                try db.execute(sql: "UPDATE sync_state SET last_version = 0")
            }
            try db.execute(sql: "UPDATE sync_state SET owner_id = ?", arguments: [owner])
            return emptied
        }
    }

    /// The user whose data this is; nil until the first sign-in.
    public func owner() throws -> UUID? {
        try writer.read { db in try UUID.fetchOne(db, sql: "SELECT owner_id FROM sync_state") }
    }

    /// Every table with the user's data or edits: all but GRDB's and SQLite's own and sync_state.
    private static func dataTables(_ db: Database) throws -> [String] {
        try String.fetchAll(
            db,
            sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                  AND name != 'sync_state'
                """)
    }

    // MARK: Sync (used by SyncEngine)

    /// Ask the server for the changes after this version.
    func lastVersion() throws -> Int64 {
        try writer.read { db in
            try Int64.fetchOne(db, sql: "SELECT last_version FROM sync_state") ?? 0
        }
    }

    /// Stores one page from the server, all or nothing.
    func apply(_ page: ChangePage) throws {
        try writer.write { db in
            for row in page.connections {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("connections", row.value.id, db)
            }
            for row in page.accounts {
                try row.deletedAt == nil ? row.value.save(db) : delete("accounts", row.value.id, db)
            }
            for row in page.balances {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("balance_snapshots", row.value.id, db)
            }
            for row in page.categories {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("categories", row.value.id, db)
            }
            for row in page.people {
                try row.deletedAt == nil ? row.value.save(db) : delete("people", row.value.id, db)
            }
            for row in page.events {
                try row.deletedAt == nil ? row.value.save(db) : delete("events", row.value.id, db)
            }
            for row in page.rules {
                try row.deletedAt == nil ? row.value.save(db) : delete("rules", row.value.id, db)
            }
            for row in page.dismissedSuggestions {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("dismissed_suggestions", row.value.id, db)
            }
            if let row = page.preferences {  // one row, never deleted
                try row.value.save(db)
            }
            for row in page.movements {  // a deleted movement takes its splits with it
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("movements", row.value.id, db)
            }
            try db.execute(
                sql: "UPDATE sync_state SET last_version = MAX(last_version, ?)",
                arguments: [page.until])
        }
    }

    /// What to send now: all of them but the ones held back (`HeldEdits`).
    func pendingMutations() throws -> [Mutation] {
        let pending = try writer.read(Outbox.all)
        return held.withLock { held in pending.filter { !held.contains($0.id) } }
    }

    /// What the server answered to `pushed`. Applied edits become the server's data; edits the
    /// server refused are dropped. Either way they leave the outbox.
    func acknowledge(pushed: [Mutation], results: [MutationResult]) throws {
        let byID = Dictionary(uniqueKeysWithValues: pushed.map { ($0.id, $0) })
        try writer.write { db in
            for result in results {
                guard let mutation = byID[result.id] else { continue }
                try Outbox.remove(id: mutation.id, db)
                guard result.outcome == .applied else { continue }
                switch mutation {
                case .upsertCategory(_, let category):
                    try category.save(db)  // the next pull brings the server's archive time
                    continue
                case .upsertRule(_, let rule):
                    try rule.save(db)
                    continue
                case .deleteRule(_, let ruleID):
                    try delete("rules", ruleID, db)
                    continue
                case .deleteEvent(_, let eventID):
                    // As the server did: its new block versions come with the next pull.
                    try db.execute(
                        sql: "UPDATE splits SET event_id = NULL WHERE event_id = ?",
                        arguments: [eventID])
                    try delete("events", eventID, db)
                    continue
                case .upsertAccount(_, let account):
                    try account.save(db)
                    continue
                case .renameAccount(_, let accountID, let name):
                    try db.execute(
                        sql: "UPDATE accounts SET name = ? WHERE id = ?",
                        arguments: [name, accountID])
                    continue
                case .addBalanceSnapshot(_, let snapshot):
                    try snapshot.save(db)
                    continue
                case .deleteMovement(_, let movementID):
                    try delete("movements", movementID, db)
                    continue
                case .dismissSuggestion(_, let no):
                    try no.save(db)
                    continue
                case .setTrackingStart(_, let day):
                    var preferences = try Preferences.fetchOrNew(db)
                    preferences.trackingStart = day
                    try preferences.save(db)
                    continue
                case .setHomeCards(_, let cards):
                    var preferences = try Preferences.fetchOrNew(db)
                    preferences.homeCards = cards
                    try preferences.save(db)
                    continue
                case .linkTransfer(_, let a, let b), .unlinkTransfer(_, let a, let b):
                    for id in [a, b] {
                        try MovementBlock.fetchOne(db, id: id)?.applying(mutation).save(db)
                    }
                    continue
                case .unmergeMovements(_, var survivor, let merged, _):
                    if let version = result.splitsVersion {
                        survivor.splitsVersion = version
                        try Outbox.rebaseSplits(movementID: survivor.id, onto: version, db)
                    }
                    try survivor.save(db)
                    try merged.save(db)  // its block version comes with the next pull
                    continue
                case .mergeMovements(_, let survivorID, let mergedID):
                    if let survivor = try MovementBlock.fetchOne(db, id: survivorID),
                        let merged = try MovementBlock.fetchOne(db, id: mergedID)
                    {
                        try Reconciliation.merged(survivor: survivor, other: merged).save(db)
                    }
                    try delete("movements", mergedID, db)
                    continue
                case .upsertManualMovement(_, var typed, _),
                    .upsertGeneratedMovement(_, var typed, _):
                    if let current = try MovementBlock.fetchOne(db, id: typed.id) {
                        typed.splitsVersion = current.splitsVersion
                    }
                    if let version = result.splitsVersion {
                        typed.splitsVersion = version
                        try Outbox.rebaseSplits(movementID: typed.id, onto: version, db)
                    }
                    try typed.save(db)
                    continue
                default:
                    break
                }
                guard let movementID = mutation.movementID,
                    var block = try MovementBlock.fetchOne(db, id: movementID)
                else { continue }
                block = block.applying(mutation)
                if let version = result.splitsVersion {
                    block.splitsVersion = version
                    try Outbox.rebaseSplits(movementID: movementID, onto: version, db)
                }
                try block.save(db)
            }
        }
    }

    private func delete(_ table: String, _ id: UUID, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM \(table) WHERE id = ?", arguments: [id])
    }
}

extension Feed {
    /// Accounts in the order to show them: banks first, then files, then the ones I type.
    var order: Int {
        switch self {
        case .bank: 0
        case .csv: 1
        case .manual: 2
        }
    }
}
