import SpiccioliCore
import SwiftUI

/// The banners of the last sync, on top of Home, Inbox and Movimenti: offline in ink, a
/// permission to renew in tangerine, a bank that will be tried again in white. Above them, while
/// a pull to refresh waits for the banks, a white row with a spinner.
struct SyncNoticesView: View {
    let notices: [SyncNotice]
    var isRefreshing = false
    /// Opens Banche, where a permission is renewed.
    let showBanks: () -> Void
    @Environment(\.isOnSheet) private var isOnSheet

    var body: some View {
        Group {
            if isRefreshing { refreshing }
            ForEach(notices, id: \.self) { notice in
                banner(notice)
            }
        }
        .animation(.snappy, value: isRefreshing)
    }

    /// "Aggiorno le banche…": the system's spinner hides under the status bar on the tabs.
    private var refreshing: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(Palette.accentText)
            Text("Aggiorno le banche…")
                .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.ink)
        .padding(.vertical, Spacing.medium)
        .padding(.horizontal, 14)
        .background(
            isOnSheet ? Palette.fill : Palette.surface, in: .rect(cornerRadius: Radius.small)
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
        .accessibilityElement(children: .combine)
    }

    private func banner(_ notice: SyncNotice) -> Banner {
        switch notice {
        case .offline:
            Banner(
                tone: .offline, title: "Sei offline.",
                text: "Puoi continuare: sincronizzo appena torna la rete.")
        case .consentExpired(let banks):
            Banner(
                tone: .attention, title: "\(Self.list(banks)): permesso scaduto.",
                text: "Non arrivano più movimenti.", actionTitle: "Rinnova", action: showBanks)
        case .consentExpiring(let banks):
            Banner(
                tone: .attention, title: "\(Self.list(banks)): permesso in scadenza.",
                text: "Rinnovalo per non perdere movimenti.", actionTitle: "Rinnova",
                action: showBanks)
        case .banksNotAnswering(let banks):
            Banner(
                tone: .calm,
                title: "\(Self.list(banks)) non \(banks.count == 1 ? "risponde" : "rispondono").",
                text: "Riprovo da solo più tardi, non devi fare niente.")
        case .other(let text):
            Banner(problem: text)
        }
    }

    /// The toast when a pull to refresh ends: "3 movimenti nuovi", "Tutto aggiornato", or why
    /// nothing came ("Niente di nuovo: Revolut è stata aggiornata un attimo fa.").
    static func toast(for outcome: RefreshOutcome) -> String? {
        switch outcome {
        case .newMovements(1): "1 movimento nuovo"
        case .newMovements(let count): "\(count) movimenti nuovi"
        case .upToDate: "Tutto aggiornato, niente di nuovo"
        case .blocked(let banks) where banks.count == 1:
            "Niente di nuovo: \(banks[0].institution) \(banks[0].reason)."
        case .blocked(let banks): "Niente di nuovo per ora da \(list(banks.map(\.institution)))."
        case .silent: nil
        }
    }

    /// "Fineco", "Fineco e Revolut", "Fineco, Revolut e Intesa".
    static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " e " + last
    }
}

extension View {
    /// Pull to refresh the banks. A bank that only refused for now is said once, in a toast that
    /// leaves by itself, instead of a banner that would stay on every tab. A screen with a bar
    /// shows the system's spinner; one without needs ours (`PullSpinner`).
    func refreshingBanks(_ model: MovementsModel, hasBar: Bool = false) -> some View {
        modifier(RefreshBanks(model: model, hasBar: hasBar))
    }
}

private struct RefreshBanks: ViewModifier {
    let model: MovementsModel
    let hasBar: Bool
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        let refreshable = content.refreshable {
            if let toast = SyncNoticesView.toast(for: await model.refresh()) {
                toasts.show(toast)
            }
        }
        if hasBar {
            refreshable
        } else {
            refreshable.pullSpinner(spinning: model.isRefreshing)
        }
    }
}
