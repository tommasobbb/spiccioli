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
        #expect(layout.texts == ["spent", "week_review", "shortcuts", "where_it_went"])

        layout.add(.trips)
        layout.move(from: [4], to: 3)
        #expect(layout.texts == nil)
    }

    @Test func aCardOfTheFutureAndADoubleOneAreSkipped() {
        let layout = HomeLayout(texts: ["trips", "from_the_future", "spent", "trips"])

        #expect(layout.cards == [.trips, .spent])
    }

    @Test(arguments: HomeCard.allCases)
    func everyCardComesBackFromItsText(_ card: HomeCard) {
        #expect(HomeCard(text: card.text) == card)
    }

    @Test func whatIsNotThereCanBeAdded() {
        var layout = HomeLayout(cards: [.spent, .whereItWent])
        #expect(layout.addable == [.weekReview, .shortcuts, .trips])

        layout.add(.trips)
        layout.add(.trips)

        #expect(layout.cards == [.spent, .whereItWent, .trips])
        #expect(layout.addable == [.weekReview, .shortcuts])
    }

    @Test func movingWorksLikeADraggedRow() {
        var layout = HomeLayout(cards: [.spent, .weekReview, .shortcuts])

        layout.move(from: [0], to: 3)
        #expect(layout.cards == [.weekReview, .shortcuts, .spent])

        layout.move(from: [2], to: 0)
        #expect(layout.cards == [.spent, .weekReview, .shortcuts])

        layout.move(from: [1], to: 1)
        #expect(layout.cards == [.spent, .weekReview, .shortcuts])
    }
}
