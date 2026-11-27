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
        case .banksBlocked(let banks):
            Banner(
                tone: .calm, title: "Niente di nuovo per ora.",
                text: banks.map { "\($0.institution): \($0.reason)." }.joined(separator: " "))
        case .other(let text):
            Banner(problem: text)
        }
    }

    /// "Fineco", "Fineco e Revolut", "Fineco, Revolut e Intesa".
    static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " e " + last
    }
}
