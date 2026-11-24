import SpiccioliCore

extension Movement {
    /// What the shop charged, when it was in another currency than the account's (a card
    /// payment abroad).
    var shownOriginalAmount: Money? {
        guard let original = originalAmount, original.currency != amount.currency else {
            return nil
        }
        return original
    }

    /// The value in the base currency, when the account is in another currency and the
    /// server has sent it (a foreign amount I typed waits for its rate).
    var shownBaseAmount: Money? {
        baseAmount.currency == amount.currency || isAwaitingRate ? nil : baseAmount
    }

    /// The amounts shown in small under the account's amount: the shop's first, then the base
    /// value; once when both are in the same currency (a franc account paying in euro).
    var otherAmounts: [Money] {
        switch (shownOriginalAmount, shownBaseAmount) {
        case (let original?, let base?) where original.currency == base.currency: [original]
        case (let original, let base): [original, base].compactMap { $0 }
        }
    }
}
