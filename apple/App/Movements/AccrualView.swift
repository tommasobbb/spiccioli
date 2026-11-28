import SpiccioliCore
import SwiftUI

/// Su più mesi (competenza): the yearly car insurance paid in January counts a twelfth on each
/// month of the summary. One screen for two callers: the detail saves at once, the split editor
/// writes it into its draft. `save` returns false when the change was refused (the model's
/// message says why); the screen then stays.
struct AccrualView: View {
    let look: CategoryLook
    let title: String
    let subtitle: String
    /// What the piece moved, without its sign.
    let amount: Money
    /// The month of the payment: where the whole amount would count otherwise.
    let paidIn: CalendarMonth
    /// What it had when the screen opened: with one, "Non spalmare" takes it away.
    let current: Accrual?
    let save: (Accrual?) -> Bool
    @State private var accrual: Accrual
    @Environment(\.dismiss) private var dismiss

    init(
        look: CategoryLook, title: String, subtitle: String, amount: Money,
        paidIn: CalendarMonth, current: Accrual?, save: @escaping (Accrual?) -> Bool
    ) {
        self.look = look
        self.title = title
        self.subtitle = subtitle
        self.amount = amount
        self.paidIn = paidIn
        self.current = current
        self.save = save
        _accrual = State(initialValue: current ?? Accrual(start: paidIn, months: 12))
    }

    private static let grid = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

    /// The first month's part (the first months take the cents left over).
    private var monthly: Money {
        let part = accrual.part(of: amount.amount, in: accrual.start) ?? 0
        return (try? Money(part, currency: amount.currency)) ?? amount
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                MovementHeader(look: look, title: title, subtitle: subtitle)
                hero
                monthsCard
                Text(sentence)
                    .typeStyle(.caption)
                    .padding(.horizontal, Spacing.tight)
                Button("Salva") {
                    if save(accrual) { dismiss() }
                }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.top, Spacing.small)
                if current != nil {
                    Button("Non spalmare") {
                        if save(nil) { dismiss() }
                    }
                    .buttonStyle(.ghost(.regular, fullWidth: true))
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Su più mesi")
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nel riepilogo vedrai")
                .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                .opacity(0.85)
            HeroAmount(money: monthly, size: 56)
            // The font only: a type style would paint it ink on the cobalt card.
            Text("al mese, per \(accrual.months) mesi").font(TypeStyle.strong.font)
        }
        .card(.accent)
        .overlay(alignment: .topTrailing) {
            Doodle.sparkle(size: 26).padding(.top, 14).padding(.trailing, 18)
        }
    }

    private var monthsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Quanti mesi").typeStyle(.strong)
                Spacer()
                Button("Un mese in meno", systemImage: "minus") { accrual.months -= 1 }
                    .buttonStyle(.icon)
                    .disabled(accrual.months <= Accrual.allowedMonths.lowerBound)
                Text("\(accrual.months)")
                    .font(AppFont.display(26).monospacedDigit())
                    .frame(minWidth: 40)
                Button("Un mese in più", systemImage: "plus") { accrual.months += 1 }
                    .buttonStyle(.icon)
                    .disabled(accrual.months >= Accrual.allowedMonths.upperBound)
            }
            HStack {
                Text("Dal mese").typeStyle(.strong)
                Spacer()
                // A Menu is a button that opens a list of choices (like a dropdown <select>).
                Menu {
                    ForEach(startChoices, id: \.self) { month in
                        Button(month.displayName) { accrual.start = month }
                    }
                } label: {
                    Chip(title: accrual.start.displayName, systemImage: "calendar")
                }
                .buttonStyle(.plain)
            }
            LazyVGrid(columns: Self.grid, spacing: 6) {
                ForEach(0..<accrual.months, id: \.self) { index in
                    monthCell(accrual.start.adding(months: index), first: index == 0)
                }
            }
        }
        .card()
    }

    /// "gen", and its year under it on the first month and on every January. The payment's
    /// month in cobalt.
    private func monthCell(_ month: CalendarMonth, first: Bool) -> some View {
        let isPayment = month == paidIn
        let date = month.firstDay.startOfDay()
        return VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated)))
                .font(AppFont.text(12, weight: .bold, relativeTo: .caption))
            if first || month.month == 1 {
                Text(date.formatted(.dateTime.year(.twoDigits)))
                    .font(AppFont.text(10, weight: .semibold, relativeTo: .caption2))
                    .opacity(0.7)
            }
        }
        .foregroundStyle(isPayment ? Palette.onAccent : Palette.ink)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(
            isPayment ? Palette.accent : Palette.accentSoft, in: .rect(cornerRadius: 10))
    }

    /// "A gennaio non vedrai un picco di 480,00 €: ogni mese conta 40,00 €."
    private var sentence: String {
        let format = { (money: Money) in money.amount.formatted(.currency(code: money.currency)) }
        return "A \(paidIn.shortName) non vedrai un picco di \(format(amount)): "
            + "ogni mese conta \(format(monthly))."
    }

    /// A year before and after the payment, and the start already chosen if it is further.
    private var startChoices: [CalendarMonth] {
        Set((-12...12).map { paidIn.adding(months: $0) } + [accrual.start]).sorted()
    }
}
