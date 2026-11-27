import Foundation

extension Movement {
    /// The movement's own name: my title, else who was paid, else the bank's description.
    /// Nil when all are blank: a Spesa rapida saved without "Dove?" has none, and the screens
    /// then name it by its category.
    public var name: String? {
        [title, counterparty, description]
            .lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}
