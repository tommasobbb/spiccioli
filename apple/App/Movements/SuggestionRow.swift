import SpiccioliCore
import SwiftUI

/// One suggestion with its question and the two answers. Used in "Da confermare" and in the
/// movement's details.
struct SuggestionRow: View {
    let suggestion: Suggestion
    let model: MovementsModel
    let accounts: AccountsModel

    var body: some View {
        let pair = model.blocks(of: suggestion)
        VStack(alignment: .leading, spacing: 10) {
            Text(question(about: pair)).typeStyle(.cardTitle)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(pair) { block in
                    box(for: block)
                }
            }
            if let explanation {
                Text(explanation).typeStyle(.caption).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 10) {
                Button("No") { model.dismiss(suggestion) }
                    .buttonStyle(.ghost(.small))
                // Larger: it is the likely answer.
                Button(yes, systemImage: "checkmark") { model.accept(suggestion) }
                    .buttonStyle(.primary(.small, fullWidth: true))
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 2)
    }

    /// One movement of the pair in a light box: where it comes from and its amount, and what
    /// is still expected back when it is an advance.
    private func box(for block: MovementBlock) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Spacing.small) {
                Text(line(for: block)).lineLimit(1)
                Spacer(minLength: 0)
                MoneyText(money: block.movement.amount, tone: .flow)
            }
            .font(AppFont.text(13.5, relativeTo: .footnote))
            if let missing = model.stillExpected(for: suggestion, in: block) {
                Text(
                    "aspetti ancora \(missing.amount, format: .currency(code: missing.currency))"
                )
                .typeStyle(.caption)
                .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Spacing.small)
        .background(Palette.background, in: .rect(cornerRadius: Radius.small))
    }

    /// What "Sì" says it will do.
    private var yes: String {
        switch suggestion.kind {
        case .merge: "Sì, uniscili"
        case .transfer: "Sì, è un giroconto"
        case .refund: "Sì, è un rimborso"
        case .funding, .event, .trip: "Sì"
        }
    }

    /// One line on what saying yes means, where it is not obvious from the question.
    private var explanation: String? {
        switch suggestion.kind {
        case .merge: "Li unisco in un solo movimento."
        case .transfer: "Non conta come spesa."
        case .funding, .refund, .event, .trip: nil
        }
    }

    private func question(about pair: [MovementBlock]) -> String {
        switch suggestion.kind {
        case .merge:
            return "Stesso pagamento?"
        case .transfer:
            let names = pair.compactMap { accounts.account(id: $0.movement.accountID)?.displayName }
            return names.count == 2
                ? "Giroconto tra \(names[0]) e \(names[1])?" : "Giroconto tra i tuoi conti?"
        case .funding:
            // The card's row and the shop's on the wallet: the lines below show both amounts.
            let wallet = pair.lazy.compactMap { accounts.account(id: $0.movement.accountID) }
                .first(where: \.isFedWallet)
            return "Pagato con \(wallet?.displayName ?? "PayPal")?"
        case .refund:
            return "Rimborso di questa spesa?"
        case .event:
            return "Fa parte dell'evento?"  // asked in the event's detail, not here
        case .trip:
            return "Un viaggio?"  // asked in the summary, not here
        }
    }

    /// "Segnato a mano · Bar · 20 nov", "Banca · BAR MARIO SRL · 21 nov".
    private func line(for block: MovementBlock) -> String {
        let movement = block.movement
        let origin =
            movement.sourceRecordID == nil
            ? "Segnato a mano" : accounts.account(id: movement.accountID)?.displayName ?? "Banca"
        let day = movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated))
        return [origin, movement.displayTitle, day].joined(separator: " · ")
    }
}
