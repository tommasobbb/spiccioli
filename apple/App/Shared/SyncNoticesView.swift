import SpiccioliCore
import SwiftUI

/// The banners of the last sync, on top of Home, Inbox and Movimenti: offline in ink, a
/// permission to renew in tangerine, a bank that will be tried again in white.
struct SyncNoticesView: View {
    let notices: [SyncNotice]
    /// Opens Banche, where a permission is renewed.
    let showBanks: () -> Void

    var body: some View {
        ForEach(notices, id: \.self) { notice in
            banner(notice)
        }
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
        case .banksNotAnswering(let banks):
            Banner(
                tone: .calm,
                title: "\(Self.list(banks)) non \(banks.count == 1 ? "risponde" : "rispondono").",
                text: "Riprovo da solo più tardi, non devi fare niente.")
        case .other(let text):
            Banner(problem: text)
        }
    }

    /// The toast after a pull to refresh where banks refused for now: "Niente di nuovo da Revolut:
    /// aggiornata da poco." One reason when they share it, none when they don't (too long).
    static func toast(for banks: [BlockedBank]) -> String? {
        guard !banks.isEmpty else { return nil }
        let names = list(banks.map(\.institution))
        let reasons = Set(banks.map(\.reason))
        guard reasons.count == 1, let reason = reasons.first else {
            return "Niente di nuovo per ora da \(names)."
        }
        return "Niente di nuovo da \(names): \(reason)."
    }

    /// "Fineco", "Fineco e Revolut", "Fineco, Revolut e Intesa".
    static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " e " + last
    }
}

extension View {
    /// Pull to refresh the banks. A bank that only refused for now is said once, in a toast that
    /// leaves by itself, instead of a banner that would stay on every tab.
    func refreshingBanks(_ model: MovementsModel) -> some View {
        modifier(RefreshBanks(model: model))
    }
}

private struct RefreshBanks: ViewModifier {
    let model: MovementsModel
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content.refreshable {
            if let toast = SyncNoticesView.toast(for: await model.refresh()) { toasts.show(toast) }
        }
    }
}
