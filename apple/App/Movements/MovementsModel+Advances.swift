import Foundation
import SpiccioliCore

/// Advances and refunds on the movements screens: what I said about an expense I paid for
/// others too, and which expenses a refund pays back. Both travel inside the split, through the
/// same edit as the rest of its meaning (`replaceSplits`), so they work offline.
extension MovementsModel {
    /// Where an expense I paid for others stands; nil when there is nothing to say.
    func advanceStatus(of split: Split, in block: MovementBlock) -> AdvanceStatus? {
        advances.status(
            of: split, in: block.movement, baseCurrency: block.movement.baseAmount.currency)
    }

    /// Under the expense of a refund suggestion: what its advance still waits for. Nil for the
    /// other movement, or when I don't know yet how much.
    func stillExpected(for suggestion: Suggestion, in block: MovementBlock) -> Money? {
        guard suggestion.kind == .refund,
            let expense = block.splits.first(where: {
                [suggestion.a, suggestion.b].contains($0.id)
            })
        else { return nil }
        return advanceStatus(of: expense, in: block)?.missing
    }

    /// The refunds matched to an expense split, oldest first.
    func refunds(of splitID: UUID) -> [MatchedRefund] {
        advances.refunds(of: splitID)
    }

    /// What I said about an expense of `id` (nil: I paid only for me). Touching it makes the
    /// split mine (rule 3).
    func setAdvance(_ advance: Advance?, on splitID: UUID, of id: UUID) {
        guard let block = block(id: id),
            let index = block.splits.firstIndex(where: { $0.id == splitID }),
            block.splits[index].advance != advance
        else { return }
        var splits = block.splits
        splits[index].advance = advance
        splits[index].classifiedBy = .user
        save(splits, of: block)
    }

    /// Where each person who owes me on an expense stands, in the order I listed them.
    func debtorStatus(of split: Split, in block: MovementBlock) -> [DebtorStatus] {
        advances.debtorStatus(
            of: split, in: block.movement, baseCurrency: block.movement.baseAmount.currency)
    }

    /// A new person with this name, or nil (and a message) when the name is empty.
    func addPerson(named name: String) -> Person? {
        do {
            return try store.addPerson(named: name)
        } catch {
            message = "Scrivi un nome."
            return nil
        }
    }

    /// Someone else owes me on this expense, with an equal share for now.
    func addDebtor(_ person: Person, on splitID: UUID, of id: UUID) {
        editDebtors(on: splitID, of: id) { debtors in
            guard !debtors.contains(where: { $0.personID == person.id }) else { return }
            debtors.append(Debtor(personID: person.id))
        }
    }

    func removeDebtor(_ personID: UUID, on splitID: UUID, of id: UUID) {
        editDebtors(on: splitID, of: id) { $0.removeAll { $0.personID == personID } }
    }

    /// The share I write for someone; nil goes back to an equal one.
    func setDebtorShare(_ share: Money?, for personID: UUID, on splitID: UUID, of id: UUID) {
        editDebtors(on: splitID, of: id) { debtors in
            guard let index = debtors.firstIndex(where: { $0.personID == personID }) else {
                return
            }
            debtors[index].share = share
        }
    }

    private func editDebtors(on splitID: UUID, of id: UUID, _ change: (inout [Debtor]) -> Void) {
        guard var advance = block(id: id)?.splits.first(where: { $0.id == splitID })?.advance
        else { return }
        change(&advance.debtors)
        setAdvance(advance, on: splitID, of: id)
    }

    /// "Chiudi: il resto è mio": what did not come back is mine, from today.
    func closeAdvance(on splitID: UUID, of id: UUID, closed: Bool) {
        guard var advance = block(id: id)?.splits.first(where: { $0.id == splitID })?.advance
        else { return }
        advance.closedOn = closed ? CalendarDay(Date()) : nil
        setAdvance(advance, on: splitID, of: id)
    }

    /// Splits checked like the server checks them, then saved (and sent when online).
    func save(_ splits: [Split], of block: MovementBlock) {
        do throws(AdvanceError) {
            try block.movement.checkAdvances(splits)
        } catch {
            message = error.message
            return
        }
        guard splits != block.splits else { return }
        edit { try store.replaceSplits(splits, movementID: block.id) }
    }
}

// MARK: - "È un rimborso? Di cosa?"

extension MovementsModel {
    /// The expenses this refund could pay back: open advances first, then recent expenses.
    func refundCandidates(for block: MovementBlock, splitID: UUID) -> [RefundCandidate] {
        advances.refundCandidates(for: block, splitID: splitID, in: blocks)
    }

    /// What the refund split is worth in the base currency, where allocations are.
    func refundAmount(of split: Split, in block: MovementBlock) -> Money {
        try! Money(
            Advances.baseAmount(of: split, in: block.movement),
            currency: block.movement.baseAmount.currency)
    }

    /// The refund divided among `expenseSplitIDs`, in proportion to what each still misses.
    func proposedAllocations(for split: Split, in block: MovementBlock, to expenseSplitIDs: [UUID])
        -> [RefundAllocation]
    {
        advances.proposeAllocations(
            of: refundAmount(of: split, in: block), refundSplitID: split.id, to: expenseSplitIDs)
    }

    /// Who probably sent this refund: the only person owing me on those expenses whose name is
    /// in the counterparty.
    func proposedSender(of block: MovementBlock, for expenseSplitIDs: [UUID]) -> UUID? {
        advances.proposeSender(of: block.movement, for: expenseSplitIDs, people: people)
    }

    /// The people owing me on these expenses first (in the order I listed them), then everyone
    /// else I named.
    func possibleSenders(for expenseSplitIDs: [UUID]) -> [Person] {
        let owing = expenseSplitIDs.flatMap { id in
            blocks.lazy.flatMap(\.splits).first { $0.id == id }?.advance?.debtors.map(\.personID)
                ?? []
        }
        var seen = Set<UUID>()
        let first = owing.compactMap { id in seen.insert(id).inserted ? person(id) : nil }
        return first + people.filter { !seen.contains($0.id) }
    }

    /// The split becomes a refund paying back `allocations`, from `personID`, in the category of
    /// the expense it pays back most (where what is not matched counts). True when saved.
    func matchRefund(
        _ splitID: UUID, of id: UUID, to allocations: [RefundAllocation], from personID: UUID?
    ) -> Bool {
        guard let block = block(id: id) else { return false }
        let largest = allocations.max { $0.amount.amount < $1.amount.amount }
        let categoryID =
            largest.flatMap { allocation in
                blocks.lazy.flatMap(\.splits).first { $0.id == allocation.expenseSplitID }
            }?.categoryID ?? block.splits.first { $0.id == splitID }?.categoryID
        let splits: [Split]
        do throws(AdvanceError) {
            splits = try block.matchingRefund(
                splitID, to: allocations, categoryID: categoryID, from: personID)
        } catch {
            message = error.message
            return false
        }
        save(splits, of: block)
        return true
    }

    /// The expense an allocation points to, if it is still there.
    func expense(of allocation: RefundAllocation) -> (MovementBlock, Split)? {
        for block in blocks {
            if let split = block.splits.first(where: { $0.id == allocation.expenseSplitID }) {
                return (block, split)
            }
        }
        return nil
    }
}
