import Foundation
import Testing

@testable import SpiccioliCore

func rule(
    _ text: String? = "esselunga", position: Int = 0, account: UUID? = nil,
    direction: RuleDirection = .any, min: String? = nil, max: String? = nil,
    kind: SplitKind = .expense, category: UUID? = nil, to transferAccount: UUID? = nil,
    sure: Bool = false, id: UUID = UUID()
) -> Rule {
    Rule(
        id: id, position: position, text: text, accountID: account, direction: direction,
        amountMin: min.map { Decimal(string: $0)! }, amountMax: max.map { Decimal(string: $0)! },
        kind: kind, categoryID: category, transferAccountID: transferAccount, sure: sure)
}

func movement(
    _ counterparty: String? = "ESSELUNGA MILANO", description: String = "POS 1234",
    amount: String = "-32.10", account: UUID = UUID(), review: Review = .new,
    mergedInto: UUID? = nil
) -> MovementBlock {
    MovementBlock(
        movement: Movement(
            id: UUID(), accountID: account, sourceRecordID: UUID(),
            date: try! CalendarDay(year: 2026, month: 11, day: 20), bookingDate: nil,
            amount: eur(amount), originalAmount: nil, baseAmount: eur(amount),
            counterparty: counterparty, description: description, title: nil, status: .booked,
            origin: .source, review: review, mergedInto: mergedInto, transferWith: nil,
            createdAt: Date(timeIntervalSince1970: 0)),
        splits: [Split(id: UUID(), amount: eur(amount), kind: nil, classifiedBy: .auto)],
        splitsVersion: 3)
}

@Suite("A rule's conditions")
struct RuleMatchTests {
    @Test(arguments: ["esselunga", "  Esselunga ", "ESSELUNGA milano"])
    func textIgnoresCaseAndSpaces(_ text: String) {
        #expect(rule(text).matches(movement().movement))
    }

    @Test func textIgnoresAccents() {
        #expect(rule("caffe").matches(movement("Caffè  del Corso").movement))
        #expect(rule("CAFFÈ").matches(movement("caffe del corso").movement))
    }

    @Test func textIsLookedForInTheDescriptionToo() {
        #expect(rule("pos 1234").matches(movement(nil).movement))
    }

    @Test func textThatIsNotThereDoesNotMatch() {
        #expect(!rule("coop").matches(movement().movement))
    }

    @Test func accountMustBeTheSame() {
        let account = UUID()
        #expect(rule(account: account).matches(movement(account: account).movement))
        #expect(!rule(account: account).matches(movement().movement))
    }

    @Test func directionLooksAtTheSign() {
        let spent = movement(amount: "-5").movement
        let received = movement(amount: "5").movement
        #expect(rule(direction: .outflow).matches(spent))
        #expect(!rule(direction: .outflow).matches(received))
        #expect(rule(direction: .inflow).matches(received))
        #expect(!rule(direction: .inflow).matches(spent))
        #expect(rule(direction: .any).matches(received))
    }

    @Test(arguments: [
        ("-1.00", true), ("-3.00", true), ("-2.20", true), ("-0.99", false),
        ("-3.01", false), ("2.00", true),
    ])
    func amountBoundsAreIncludedAndOnTheAbsoluteValue(_ amount: String, _ expected: Bool) {
        let coffee = rule(nil, min: "1", max: "3")
        #expect(coffee.matches(movement(amount: amount).movement) == expected)
    }

    @Test func allConditionsMustHold() {
        let account = UUID()
        let strict = rule("bar", account: account, direction: .outflow, max: "3")
        #expect(strict.matches(movement("Bar Mario", amount: "-1.20", account: account).movement))
        #expect(!strict.matches(movement("Bar Mario", amount: "-5", account: account).movement))
    }
}

@Suite("Checking a rule before saving it")
struct RuleCheckTests {
    @Test func aRuleNeedsAtLeastOneCondition() {
        #expect(throws: RuleError.noCondition) { try rule("  ").check(category: nil) }
    }

    @Test func anAmountAloneIsACondition() throws {
        try rule(nil, min: "1").check(category: nil)
    }

    @Test(arguments: [("3", "1"), ("-1", nil), (nil, "-2")] as [(String?, String?)])
    func aBadRangeIsRefused(_ min: String?, _ max: String?) {
        #expect(throws: RuleError.badAmountRange) {
            try rule(min: min, max: max).check(category: nil)
        }
    }

    @Test func theCategoryMustFitTheKind() {
        let salary = category("Stipendio", kind: .income)
        #expect(throws: RuleError.categoryDoesNotFitKind) {
            try rule(kind: .expense, category: salary.id).check(category: salary)
        }
        #expect(throws: RuleError.categoryDoesNotFitKind) {
            try rule(kind: .transfer, category: salary.id).check(category: salary)
        }
    }
}

@Suite("Transfer rules")
struct TransferRuleTests {
    @Test func aWithdrawalRuleSendsTheMoneyToCash() {
        let atm = movement("PRELIEVO ATM", amount: "-200.00")
        let engine = RuleEngine(
            rules: [rule("prelievo", kind: .transfer, to: cashAccount.id, sure: true)],
            categories: [])

        let mutations = engine.mutations(for: [atm], newID: UUID.init)

        guard case .replaceSplits(_, _, _, let splits) = mutations.first else {
            Issue.record("expected the withdrawal to be classified")
            return
        }
        #expect(splits.map(\.kind) == [.transfer])
        #expect(splits.map(\.transferAccountID) == [cashAccount.id])
        #expect(splits.map(\.classifiedBy) == [.auto])
    }

    @Test func onlyATransferRuleNamesAnAccount() {
        #expect(throws: RuleError.transferAccountNotATransfer) {
            try rule(to: cashAccount.id).check(category: nil)
        }
        #expect(throws: RuleError.transferToSameAccount) {
            try rule(account: cashAccount.id, kind: .transfer, to: cashAccount.id)
                .check(category: nil)
        }
    }

    @Test func aRuleNeverSendsMoneyToTheAccountItComesFrom() {
        let onCash = movement("PRELIEVO", amount: "-20.00", account: cashAccount.id)
        let engine = RuleEngine(
            rules: [rule("prelievo", kind: .transfer, to: cashAccount.id)], categories: [])

        #expect(engine.mutations(for: [onCash], newID: UUID.init).isEmpty)
    }

    @Test func aRuleTowardAnAccountThatIsGoneIsLeftOut() {
        let atm = movement("PRELIEVO ATM", amount: "-200.00")
        let gone = UUID()  // its bank was disconnected and its data removed
        let engine = RuleEngine(
            rules: [
                rule("prelievo", position: 0, kind: .transfer, to: gone),
                rule("prelievo", position: 1, kind: .transfer, to: cashAccount.id),
            ],
            categories: [], accounts: [cashAccount])

        #expect(engine.rules.map(\.transferAccountID) == [cashAccount.id])
        #expect(engine.rule(for: atm.movement)?.transferAccountID == cashAccount.id)
    }

    @Test func aRuleOnAnAccountThatIsGoneIsLeftOut() {
        let engine = RuleEngine(
            rules: [rule("bar", account: UUID())], categories: [], accounts: [cashAccount])

        #expect(engine.rules.isEmpty)
    }

    @Test func aGeneratedHalfIsLeftToItsTransfer() {
        let half = Transfers.halves(for: [withdrawal()], accounts: accounts).values.first!
        let engine = RuleEngine(rules: [rule(nil, account: cashAccount.id)], categories: [])

        #expect(engine.mutations(for: [half], newID: UUID.init).isEmpty)
    }
}

@Suite("The rule engine")
struct RuleEngineTests {
    let groceries = category("Spesa")
    var ids: () -> UUID { { UUID() } }

    func engine(_ rules: Rule...) -> RuleEngine {
        RuleEngine(rules: rules, categories: [groceries])
    }

    @Test func aMatchingRuleClassifiesTheAutoSplit() throws {
        let block = movement()

        let mutations = engine(rule(category: groceries.id)).mutations(for: [block], newID: ids)

        guard
            case .replaceSplits(_, let movementID, let base, let splits) = try #require(
                mutations.first)
        else {
            Issue.record("expected replaceSplits")
            return
        }
        #expect(mutations.count == 1)
        #expect(movementID == block.movement.id)
        #expect(base == 3)
        let split = try #require(splits.first)
        #expect(split.id == block.splits[0].id)
        #expect(split.amount == block.splits[0].amount)
        #expect(
            (split.kind, split.categoryID, split.classifiedBy) == (.expense, groceries.id, .auto))
    }

    @Test func theFirstRuleByPositionWins() {
        let first = rule("esse", position: 0, kind: .transfer)
        let second = rule("esselunga", position: 1, category: groceries.id)

        #expect(engine(second, first).rule(for: movement().movement) == first)
    }

    @Test func aUsersSplitIsNeverTouched() {
        var block = movement()
        block.splits[0].classifiedBy = .user

        #expect(engine(rule(sure: true)).mutations(for: [block], newID: ids).isEmpty)
    }

    @Test func aMovementSplitInSeveralPiecesIsSkipped() {
        var block = movement(amount: "-10")
        block.splits = [
            Split(id: UUID(), amount: eur("-4"), kind: nil, classifiedBy: .auto),
            Split(id: UUID(), amount: eur("-6"), kind: nil, classifiedBy: .auto),
        ]

        #expect(engine(rule()).mutations(for: [block], newID: ids).isEmpty)
    }

    @Test func aMergedMovementIsSkipped() {
        #expect(engine(rule()).mutations(for: [movement(mergedInto: UUID())], newID: ids).isEmpty)
    }

    @Test func aSureRuleMarksANewMovementAsSeen() {
        let block = movement()

        let mutations = engine(rule(sure: true)).mutations(for: [block], newID: ids)

        #expect(mutations.count == 2)
        guard case .setReview(_, let movementID, let review) = mutations.last else {
            Issue.record("expected setReview")
            return
        }
        #expect((movementID, review) == (block.movement.id, .seen))
    }

    @Test func aRuleThatIsNotSureLeavesTheMovementNew() {
        let mutations = engine(rule()).mutations(for: [movement()], newID: ids)

        #expect(mutations.allSatisfy { if case .setReview = $0 { false } else { true } })
    }

    @Test func aSureRuleNeverTouchesAMovementToReview() {
        let mutations = engine(rule(sure: true)).mutations(
            for: [movement(review: .needsReview)], newID: ids)

        #expect(mutations.allSatisfy { if case .setReview = $0 { false } else { true } })
    }

    @Test func runningTwiceChangesNothingTheSecondTime() {
        let engine = engine(rule(category: groceries.id, sure: true))
        var block = movement()
        for mutation in engine.mutations(for: [block], newID: ids) {
            block = block.applying(mutation)
        }

        #expect(engine.mutations(for: [block], newID: ids).isEmpty)
    }

    @Test func aBetterRuleCorrectsWhatAnotherRuleDid() {
        var block = movement()
        block.splits[0].kind = .transfer  // an older rule said so; still .auto

        let mutations = engine(rule(category: groceries.id)).mutations(for: [block], newID: ids)

        #expect(mutations.count == 1)
    }

    @Test func noMatchingRuleChangesNothing() {
        #expect(engine(rule("coop")).mutations(for: [movement()], newID: ids).isEmpty)
    }

    @Test func anInvalidRuleIsIgnored() {
        let salary = category("Stipendio", kind: .income)
        let engine = RuleEngine(
            rules: [rule(category: salary.id), rule(category: UUID()), rule("  ")],
            categories: [salary])

        #expect(engine.rules.isEmpty)
    }

    @Test func thePreviewCountsTheMatchingMovements() {
        let movements = [movement(), movement("Coop"), movement("Esselunga Roma")].map(\.movement)

        #expect(RuleEngine.matchCount(of: rule(), in: movements) == 2)
    }
}

@Suite("Placing a new rule")
struct RuleInsertionTests {
    let groceries = category("Spesa")

    func engine(_ rules: [Rule]) -> RuleEngine {
        RuleEngine(rules: rules, categories: [groceries])
    }

    @Test func withNoMatchingRuleItGoesLast() {
        let rules = [rule("coop", position: 0), rule("lidl", position: 1)]
        let new = rule("esselunga", position: 99, category: groceries.id)

        let saved = engine(rules).inserting(new, for: movement().movement, among: rules)

        #expect(saved.map(\.id) == [new.id])
        #expect(saved.first?.position == 2)
    }

    @Test func itGoesJustBeforeTheRuleThatMatchesNow() {
        let coop = rule("coop", position: 0)
        let wrong = rule("esse", position: 1, kind: .transfer)
        let lidl = rule("lidl", position: 2)
        let rules = [coop, wrong, lidl]
        let new = rule("esselunga", position: 99, category: groceries.id)

        let saved = engine(rules).inserting(new, for: movement().movement, among: rules)

        #expect(saved.map(\.id) == [new.id, wrong.id, lidl.id])
        #expect(saved.map(\.position) == [1, 2, 3])
        let after = rules.map { old in saved.first { $0.id == old.id } ?? old } + [saved[0]]
        #expect(engine(after).rule(for: movement().movement) == saved[0])
    }

    @Test func anInvalidRuleKeepsItsPlaceInTheOrder() {
        let broken = rule(nil, position: 0)  // no condition: the engine ignores it
        let wrong = rule("esse", position: 1, kind: .transfer)
        let rules = [broken, wrong]
        let new = rule("esselunga", position: 99)

        let saved = engine(rules).inserting(new, for: movement().movement, among: rules)

        #expect(saved.map(\.id) == [new.id, wrong.id])
        #expect(saved.map(\.position) == [1, 2])
    }
}
