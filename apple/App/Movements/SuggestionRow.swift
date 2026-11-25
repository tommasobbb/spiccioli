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
        VStack(alignment: .leading, spacing: 6) {
            Text(question(about: pair)).font(.subheadline.weight(.semibold))
            ForEach(pair) { block in
                HStack {
                    Text(line(for: block)).lineLimit(1)
                    Spacer()
                    Text(
                        block.movement.amount.amount,
                        format: .currency(code: block.movement.amount.currency)
                    )
                    .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let missing = model.stillExpected(for: suggestion, in: block) {
                    Text(
                        "aspetti ancora \(missing.amount, format: .currency(code: missing.currency))"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Sì") { model.accept(suggestion) }
                    .buttonStyle(.borderedProminent)
                Button("No") { model.dismiss(suggestion) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 2)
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
