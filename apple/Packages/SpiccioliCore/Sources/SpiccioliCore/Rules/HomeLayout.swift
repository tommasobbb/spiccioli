import Foundation

// The Home is a list of cards I choose and order ("Modifica Home"), the same on every device.
// - It travels as a list of texts (`Preferences.homeCards`): a text this version of the app does
//   not know is skipped, so a newer device can have cards an older one has not.
// - No list (nil) means the app's own choice, which may change with the app. An empty list is a
//   Home I emptied.
// - The month (spent, came in, left) and the banks' notices are not cards: they are always there.
//   The month was one ("spent") until 2027-01-01: saved Homes may still list it, and skip it.

/// A card of the Home.
public enum HomeCard: Hashable, Sendable, Identifiable {
    /// Dove sono andati: the month as tiles, one per category (`Mosaic`).
    case mosaic
    /// Ritmo del mese: spent through each day, against the month before.
    case pace
    /// Chiudi la settimana.
    case weekReview
    /// The Inbox and the events.
    case shortcuts
    /// Trips the app proposes as events.
    case trips
    /// Per categoria: the same as a list.
    case whereItWent
    /// Andamento: spent in each of the last 6 or 12 months.
    case monthTrend(months: Int)
    /// Entrate e uscite in each of the last 6 or 12 months.
    case incomeAndSpending(months: Int)
    /// One category: its spending against its usual.
    case category(UUID)
    /// The largest expenses of the month.
    case largest
    /// Where I spent the most this month.
    case merchants
    /// The month as a calendar, by how much each day cost.
    case calendar

    /// How many months a card over several months can show.
    public static let monthChoices = [6, 12]

    /// One of each, as they are added; the category card is made with a category.
    public static let catalog: [HomeCard] = [
        .mosaic, .whereItWent, .pace, .calendar, .largest, .merchants, .monthTrend(months: 6),
        .incomeAndSpending(months: 6), .weekReview, .shortcuts, .trips,
    ]

    /// What makes a card the same one: its options aside, but two categories are two cards.
    public var id: String {
        switch self {
        case .mosaic: "mosaic"
        case .pace: "pace"
        case .weekReview: "week_review"
        case .shortcuts: "shortcuts"
        case .trips: "trips"
        case .whereItWent: "where_it_went"
        case .monthTrend: "month_trend"
        case .incomeAndSpending: "income_and_spending"
        case .category(let id): "category:\(id.uuidString.lowercased())"
        case .largest: "largest"
        case .merchants: "merchants"
        case .calendar: "calendar"
        }
    }

    /// How it travels: the id, and the months when it has them ("month_trend:12").
    public var text: String {
        switch self {
        case .monthTrend(let months), .incomeAndSpending(let months): "\(id):\(months)"
        default: id
        }
    }

    public init?(text: String) {
        if let card = Self.catalog.first(where: { $0.text == text }) {
            self = card
            return
        }
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let months = Int(parts[1]).flatMap { Self.monthChoices.contains($0) ? $0 : nil }
        switch (parts[0], months, UUID(uuidString: parts[1])) {
        case ("month_trend", let months?, _): self = .monthTrend(months: months)
        case ("income_and_spending", let months?, _): self = .incomeAndSpending(months: months)
        case ("category", _, let id?): self = .category(id)
        default: return nil
        }
    }

    /// About the month looked at: a month with nothing in it has nothing to show there.
    public var isAboutTheMonth: Bool {
        switch self {
        case .mosaic, .pace, .whereItWent, .largest, .merchants, .calendar: true
        case .weekReview, .shortcuts, .trips, .monthTrend, .incomeAndSpending, .category: false
        }
    }

    /// The months it shows, when it shows several and I can choose.
    public var months: Int? {
        switch self {
        case .monthTrend(let months), .incomeAndSpending(let months): months
        default: nil
        }
    }

    /// The same card over `months` months.
    public func showing(months: Int) -> HomeCard {
        switch self {
        case .monthTrend: .monthTrend(months: months)
        case .incomeAndSpending: .incomeAndSpending(months: months)
        default: self
        }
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
        .mosaic, .pace, .weekReview, .shortcuts, .trips, .monthTrend(months: 6),
    ])

    /// Nil for the app's own choice: a Home put back as it was follows the app again.
    public var texts: [String]? {
        self == .standard ? nil : cards.map(\.text)
    }

    /// The cards of the catalog not on the Home: those that can be added.
    public var addable: [HomeCard] {
        HomeCard.catalog.filter { card in !cards.contains { $0.id == card.id } }
    }

    public mutating func add(_ card: HomeCard) {
        self = HomeLayout(cards: cards + [card])
    }

    /// The card with the same id, with other options.
    public mutating func replace(with card: HomeCard) {
        cards = cards.map { $0.id == card.id ? card : $0 }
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
