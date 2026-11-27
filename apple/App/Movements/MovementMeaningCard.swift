import SpiccioliCore
import SwiftUI

/// In the detail, what the movement is: its category (or, for a transfer, the other account)
/// with who chose it, its nature, "Cambia" and "✓ Giusta" while not seen. With several pieces,
/// one small row per piece and "Modifica le parti".
struct MovementMeaningCard: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let accounts: AccountsModel
    let block: MovementBlock
    let onPickCategory: () -> Void
    let onEditSplits: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if let split = block.splits.first, block.splits.count == 1 {
                single(split)
            } else {
                pieces
            }
        }
        .card()
    }

    // MARK: - One piece

    @ViewBuilder
    private func single(_ split: Split) -> some View {
        HStack {
            Text(split.kind == .transfer ? "Giroconto" : "Categoria").typeStyle(.label)
            Spacer()
            Text(source(of: split)).typeStyle(.caption)
        }
        FlowLayout {
            if split.kind == .transfer {
                accountMenu(split)
            } else {
                Button(action: onPickCategory) {
                    Chip(
                        title: categories.path(of: split.categoryID) ?? "Scegli la categoria",
                        systemImage: categories.look(of: [split]).symbol, style: .soft)
                }
                .buttonStyle(.plain)
            }
            kindMenu(split)
        }
        if split.kind == .transfer {
            arrived(split)
        }
        // Nothing to call right while it is not classified: ⋯ › Segna come visto does that.
        let unseen = block.movement.review != .seen && split.kind != nil
        if split.kind != .transfer || unseen {
            HStack(spacing: 10) {
                if split.kind != .transfer {
                    Button("Cambia", action: onPickCategory)
                        .buttonStyle(.ghost(.small, fullWidth: true))
                }
                if unseen { confirmButton }
            }
        }
    }

    /// "automatica" when a rule said it, "scelta da te" once I did. (Which rule is not stored.)
    private func source(of split: Split) -> String {
        guard split.kind != nil else { return "da classificare" }
        return split.classifiedBy == .user ? "scelta da te" : "automatica"
    }

    /// "Natura: Spesa": a menu of the kinds. A category that does not fit the new kind goes.
    private func kindMenu(_ split: Split) -> some View {
        Menu {
            ForEach(SplitKind?.choices, id: \.self) { kind in
                Button(kind.label) {
                    model.classify(
                        block.id, as: kind, category: categories.category(id: split.categoryID),
                        transferAccountID: split.transferAccountID,
                        transferAmount: split.transferAmount)
                }
            }
        } label: {
            Chip(title: "Natura: \(split.kind.label)", systemImage: "chevron.down")
        }
        .buttonStyle(.plain)
    }

    /// "Verso Revolut" (or "Dal conto" for money in): a menu of my other accounts.
    private func accountMenu(_ split: Split) -> some View {
        let outflow = block.movement.amount.isNegative
        let target = accounts.account(id: split.transferAccountID)
        return Menu {
            Button("Da dire") { setTarget(nil) }
            ForEach(accounts.active.filter { $0.id != block.movement.accountID }) { account in
                Button(account.displayName) { setTarget(account.id) }
            }
        } label: {
            Chip(
                title: target.map { (outflow ? "Verso " : "Da ") + $0.displayName }
                    ?? (outflow ? "Verso quale conto?" : "Da quale conto?"),
                systemImage: "arrow.left.arrow.right", style: .soft)
        }
        .buttonStyle(.plain)
    }

    private func setTarget(_ target: UUID?) {
        model.classify(
            block.id, as: .transfer, category: nil, transferAccountID: target,
            transferAmount: accounts.account(id: target).flatMap {
                Transfers.suggestedAmount(for: block, to: $0)?.amount
            })
    }

    /// What arrived on a manual account in another currency (a withdrawal abroad): written in
    /// the split editor, prefilled from the bank's original amount when it says it.
    @ViewBuilder
    private func arrived(_ split: Split) -> some View {
        if let target = accounts.account(id: split.transferAccountID),
            Transfers.asksWhatArrived(on: target, from: block.movement)
        {
            if let arrived = Transfers.arrived(split, on: target) {
                KeyValueRow("Arrivati") { MoneyText(money: arrived) }
            } else {
                Button("Scrivi quanto è arrivato", systemImage: "pencil", action: onEditSplits)
                    .buttonStyle(.ghost(.small, fullWidth: true))
            }
        }
    }

    // MARK: - Several pieces

    @ViewBuilder
    private var pieces: some View {
        HStack {
            Text("Parti").typeStyle(.label)
            Spacer()
            Text("\(block.splits.count) parti").typeStyle(.caption)
        }
        VStack(spacing: 0) {
            ForEach(block.splits) { split in
                if split.id != block.splits.first?.id {
                    Divider().overlay(Palette.hairline)
                }
                HStack(spacing: Spacing.medium) {
                    CategoryBadge(look: categories.look(of: [split]), size: .small)
                    Text(label(of: split)).typeStyle(.strong).lineLimit(2)
                    Spacer(minLength: Spacing.small)
                    MoneyText(money: split.amount)
                        .font(AppFont.text(15, weight: .bold))
                }
                .padding(.vertical, Spacing.small)
            }
        }
        HStack(spacing: 10) {
            Button("Modifica le parti", action: onEditSplits)
                .buttonStyle(.ghost(.small, fullWidth: true))
            if block.movement.review != .seen { confirmButton }
        }
    }

    /// "Spesa › Supermercato", "Giroconto → Contanti (100,00 CHF)", "Rimborso".
    private func label(of split: Split) -> String {
        if split.kind == .transfer {
            guard let target = accounts.account(id: split.transferAccountID) else {
                return "Giroconto"
            }
            let arrived = Transfers.arrived(split, on: target).map {
                " (\($0.amount.formatted(.currency(code: $0.currency))))"
            }
            return "Giroconto → \(target.displayName)\(arrived ?? "")"
        }
        return categories.path(of: split.categoryID) ?? split.kind.label
    }

    /// "✓ Giusta": seen, and what a rule said it is becomes mine (as ✓ in the Inbox).
    private var confirmButton: some View {
        Button("Giusta", systemImage: "checkmark") { model.confirm(block.id) }
            .buttonStyle(.primary(.small, fullWidth: true))
    }
}
