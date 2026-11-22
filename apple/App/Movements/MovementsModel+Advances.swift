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
