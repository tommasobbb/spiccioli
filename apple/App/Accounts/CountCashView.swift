import SpiccioliCore
import SwiftUI

/// "Conta i contanti": I only say how much I have now. The app works out the difference from
/// what it expected and offers what to do with it: a movement (an expense when I have less, to
/// classify when I have more), or correct the balance only (decision log, 2026-11-27).
struct CountCashView: View {
    let model: AccountsModel
    let account: Account
    @State private var input = AmountInput()
    @State private var recordDifference = true
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .top) {
                Text(title).font(AppFont.display(22, relativeTo: .title2)).tracking(-0.4)
                Spacer()
                Button("Chiudi", systemImage: "xmark") { dismiss() }
                    .buttonStyle(.icon)
            }
            TypingAmount(input: input, currency: account.currency, size: 64)
                .padding(.vertical, Spacing.large)
                .frame(maxWidth: .infinity)
                .background { Doodle.ring() }
            if let message = model.message {
                Banner(problem: message)
            }
            gapCard
            Spacer(minLength: 0)
            Keypad(input: $input)
            Button("Aggiorna il saldo", action: save)
                .buttonStyle(.primary(.regular, fullWidth: true))
                .disabled(input.isEmpty)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.large)
        .padding(.bottom, Spacing.small)
        .background(Palette.background)
        .animation(.snappy, value: gap)
        #if os(iOS)
            .presentationDragIndicator(.visible)
        #endif
        .presentationBackground(Palette.background)
        #if os(macOS)
            .frame(minWidth: 420, minHeight: 640)
        #endif
    }

    /// "Quanto hai nel portafoglio?" for cash, "Quanto c'è su Buoni pasto?" otherwise.
    private var title: String {
        account.type == .cash
            ? "Quanto hai nel portafoglio?" : "Quanto c'è su \(account.displayName)?"
    }

    private var gap: CashCount.Gap? {
        input.isEmpty ? nil : model.gap(of: account, counted: input.decimal)
    }

    /// What the app expected, what is missing or extra, and the two choices.
    @ViewBuilder private var gapCard: some View {
        switch gap {
        case nil:
            EmptyView()
        case .matches:
            HStack(spacing: Spacing.small) {
                Pill(title: "Torna tutto", tone: .positive)
                Text("È proprio quello che risultava.").typeStyle(.body)
            }
            .card()
        case .missing(let missing):
            choices(
                "Mancano \(Self.text(missing)): piccole spese che non hai segnato?",
                record: "Sì, segnale come spesa")
        case .extra(let extra):
            choices(
                "Ce ne sono \(Self.text(extra)) in più: da dove arrivano?",
                record: "Sì, segnali da classificare")
        }
    }

    private func choices(_ question: String, record: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(Text("Ne risultavano \(expected).").bold()) \(question)")
                .typeStyle(.body)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: Spacing.small) {
                choice(record, isOn: recordDifference) { recordDifference = true }
                choice("No, correggi solo il saldo", isOn: !recordDifference) {
                    recordDifference = false
                }
            }
        }
        .card()
    }

    private func choice(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Chip(title: title, style: isOn ? .selected : .normal) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var expected: String {
        model.balances[account.id].map(Self.text) ?? ""
    }

    private static func text(_ money: Money) -> String {
        money.amount.formatted(.currency(code: money.currency))
    }

    private func save() {
        if model.countCash(account, counted: input.decimal, recordDifference: recordDifference) {
            let counted = input.decimal.formatted(.currency(code: account.currency))
            toasts.show("Saldo aggiornato: \(counted)")
            dismiss()
        }
    }
}
