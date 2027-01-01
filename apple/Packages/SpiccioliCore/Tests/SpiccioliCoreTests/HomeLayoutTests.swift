import Foundation
import Testing

@testable import SpiccioliCore

@Suite("The cards of the Home")
struct HomeLayoutTests {
    @Test func noListIsTheAppsOwnChoiceAndAnEmptyOneIsEmpty() {
        #expect(HomeLayout(texts: nil) == .standard)
        #expect(HomeLayout(texts: []).cards.isEmpty)
        #expect(HomeLayout(texts: []).texts == [])
    }

    @Test func aHomePutBackAsItWasFollowsTheAppAgain() {
        var layout = HomeLayout.standard
        #expect(layout.texts == nil)

        layout.remove(.trips)
        #expect(
            layout.texts == [
                "mosaic", "pace", "week_review", "shortcuts", "month_trend:6",
            ])

        layout.add(.trips)
        layout.move(from: [5], to: 4)
        #expect(layout.texts == nil)
    }

    @Test func aCardOfTheFutureAndADoubleOneAreSkipped() {
        let layout = HomeLayout(texts: ["trips", "from_the_future", "pace", "trips"])

        #expect(layout.cards == [.trips, .pace])
    }

    /// The month left the cards: it is the Home's upper floor.
    @Test func aHomeSavedWithTheOldMonthCardKeepsTheOthers() {
        let layout = HomeLayout(texts: ["spent", "pace", "where_it_went"])

        #expect(layout.cards == [.pace, .whereItWent])
        #expect(layout.texts == ["pace", "where_it_went"])
        #expect(layout.addable.contains(.mosaic))
    }

    @Test(arguments: HomeCard.catalog + [.monthTrend(months: 12), .category(UUID())])
    func everyCardComesBackFromItsText(_ card: HomeCard) {
        #expect(HomeCard(text: card.text) == card)
    }

    @Test func whatIsNotThereCanBeAddedOnce() {
        var layout = HomeLayout(cards: [.pace, .whereItWent])
        #expect(layout.addable.contains(.trips))
        #expect(!layout.addable.contains(.pace))

        layout.add(.trips)
        layout.add(.trips)

        #expect(layout.cards == [.pace, .whereItWent, .trips])
        #expect(!layout.addable.contains(.trips))
    }

    @Test func theMonthsAreAnOptionOfTheSameCard() {
        var layout = HomeLayout(cards: [.monthTrend(months: 6), .monthTrend(months: 12)])
        #expect(layout.cards == [.monthTrend(months: 6)])

        layout.replace(with: HomeCard.monthTrend(months: 6).showing(months: 12))

        #expect(layout.texts == ["month_trend:12"])
        #expect(!layout.addable.contains(.monthTrend(months: 6)))
    }

    @Test func twoCategoriesAreTwoCards() {
        let (food, rent) = (UUID(), UUID())

        let layout = HomeLayout(cards: [.category(food), .category(rent), .category(food)])

        #expect(layout.cards == [.category(food), .category(rent)])
        #expect(HomeLayout(texts: layout.texts) == layout)
    }

    @Test(arguments: ["month_trend", "month_trend:7", "category:nope", "spent:6", ""])
    func aTextThatIsNotACardIsSkipped(_ text: String) {
        #expect(HomeCard(text: text) == nil)
    }

    @Test func movingWorksLikeADraggedRow() {
        var layout = HomeLayout(cards: [.pace, .weekReview, .shortcuts])

        layout.move(from: [0], to: 3)
        #expect(layout.cards == [.weekReview, .shortcuts, .pace])

        layout.move(from: [2], to: 0)
        #expect(layout.cards == [.pace, .weekReview, .shortcuts])

        layout.move(from: [1], to: 1)
        #expect(layout.cards == [.pace, .weekReview, .shortcuts])
    }
}
