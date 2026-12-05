import Foundation

/// Which bundled app icon shows a bank, read from the name the bank provider gives it
/// ("FinecoBank", "Intesa Sanpaolo", "Credit Agricole Italia"). The icons are in the app's assets
/// as `bank-<key>` (apple/Tools/fetch_bank_icons.py downloads them); a bank with no icon shows its
/// initial instead.
public enum BankIcon {
    /// The icon's key, or nil when no bundled icon fits the name.
    public static func key(for institution: String) -> String? {
        let words = words(of: institution)
        return known.first { _, phrases in
            phrases.contains { phrase in contains(words, phrase: Self.words(of: phrase)) }
        }?.key
    }

    /// Asset key → the names that mean that bank, each matched as whole words: "ing" is ING, not
    /// the end of "Banking". The first bank that matches wins.
    static let known: [(key: String, phrases: [String])] = [
        ("intesa-sanpaolo", ["intesa sanpaolo", "intesa"]),
        ("isybank", ["isybank"]),
        ("unicredit", ["unicredit"]),
        ("fineco", ["fineco", "finecobank"]),
        ("poste", ["bancoposta", "poste italiane", "postepay"]),
        ("bnl", ["bnl", "banca nazionale del lavoro"]),
        ("bper", ["bper"]),
        ("banco-bpm", ["banco bpm"]),
        ("credit-agricole", ["credit agricole"]),
        ("mediolanum", ["mediolanum"]),
        ("sella", ["sella"]),
        ("ing", ["ing"]),
        ("mps", ["monte dei paschi", "mps"]),
        ("illimity", ["illimity"]),
        ("banca-generali", ["banca generali"]),
        ("deutsche-bank", ["deutsche bank"]),
        ("bbva", ["bbva"]),
        ("n26", ["n26"]),
        ("revolut", ["revolut"]),
        ("paypal", ["paypal"]),
        ("wise", ["wise"]),
        ("trade-republic", ["trade republic"]),
    ]

    /// Lowercased words without accents: "Crédit Agricole" → ["credit", "agricole"].
    private static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    private static func contains(_ words: [String], phrase: [String]) -> Bool {
        guard !phrase.isEmpty, phrase.count <= words.count else { return false }
        return (0...(words.count - phrase.count)).contains { start in
            Array(words[start..<(start + phrase.count)]) == phrase
        }
    }
}
