/// The currencies an account can be in: the base currency, and the ones the ECB publishes a
/// daily rate for, because the server turns every amount into the base currency with those
/// rates (it refuses an account in any other). The ECB's list, November 2026.
public enum Currencies {
    public static let ecb: Set<String> = [
        "AUD", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR",
        "ILS", "INR", "ISK", "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON",
        "SEK", "SGD", "THB", "TRY", "USD", "ZAR",
    ]

    /// What a new manual account can be in: the base currency first, then the others A–Z.
    public static func choices(base: String) -> [String] {
        [base] + ecb.subtracting([base]).sorted()
    }
}
