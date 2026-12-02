// The Home is a list of cards I choose and order ("Modifica Home"), the same on every device.
// - It travels as a list of texts (`Preferences.homeCards`): a text this version of the app does
//   not know is skipped, so a newer device can have cards an older one has not.
// - No list (nil) means the app's own choice, which may change with the app. An empty list is a
//   Home I emptied.
// - The header and the banks' notices are not cards: they are always there.

/// A card of the Home.
public enum HomeCard: String, CaseIterable, Hashable, Sendable, Identifiable {
    /// What I spent this month, what came in, what is left.
    case spent
    /// Chiudi la settimana.
    case weekReview = "week_review"
    /// The Inbox and the events.
    case shortcuts
    /// Trips the app proposes as events.
    case trips
    /// Dove sono andati: the month by category.
    case whereItWent = "where_it_went"

    /// About the month looked at: a month with nothing in it has nothing to show there.
    public var isAboutTheMonth: Bool {
        switch self {
        case .spent, .whereItWent: true
        case .weekReview, .shortcuts, .trips: false
        }
    }

    public var id: String { text }

    /// How it travels.
    public var text: String { rawValue }

    public init?(text: String) {
        self.init(rawValue: text)
    }
}

/// The cards of the Home, in order, each at most once.
public struct HomeLayout: Hashable, Sendable {
    public private(set) var cards: [HomeCard]

    public init(cards: [HomeCard]) {
        self.cards = cards.reduce(into: []) { kept, card in
            if !kept.contains(where: { $0.id == card.id }) { kept.append(card) }
        }
    }

    /// The Home as it travels: nil is the app's own choice.
    public init(texts: [String]?) {
        guard let texts else {
            self = .standard
            return
        }
        self.init(cards: texts.compactMap(HomeCard.init(text:)))
    }

    /// The app's own choice, until I change it.
    public static let standard = HomeLayout(cards: [
        .spent, .weekReview, .shortcuts, .trips, .whereItWent,
    ])

    /// Nil for the app's own choice: a Home put back as it was follows the app again.
    public var texts: [String]? {
        self == .standard ? nil : cards.map(\.text)
    }

    /// The cards not on the Home: those that can be added.
    public var addable: [HomeCard] {
        HomeCard.allCases.filter { card in !cards.contains { $0.id == card.id } }
    }

    public mutating func add(_ card: HomeCard) {
        self = HomeLayout(cards: cards + [card])
    }

    public mutating func remove(_ card: HomeCard) {
        cards.removeAll { $0.id == card.id }
    }

    /// Moves the cards at `offsets` before the one now at `destination`, like SwiftUI's `onMove`.
    public mutating func move(from offsets: some Collection<Int>, to destination: Int) {
        let moved = Set(offsets)
        let old = cards
        let before = old.indices.prefix(destination).filter { !moved.contains($0) }
        let after = old.indices.dropFirst(destination).filter { !moved.contains($0) }
        cards = (before + moved.sorted() + after).map { old[$0] }
    }
}
