import Foundation
import Testing

@testable import SpiccioliCore

// Foundation also brings the Objective-C runtime's `Category`: a name declared in this module
// wins over both imports.
typealias Category = SpiccioliCore.Category

func category(
    _ name: String? = "Pizza", kind: CategoryKind = .expense, parent: UUID? = nil,
    key: String? = nil, position: Int = 0, archived: Bool = false, id: UUID = UUID()
) -> Category {
    Category(
        id: id, parentID: parent, kind: kind, key: key, name: name, position: position,
        archivedAt: archived ? Date(timeIntervalSince1970: 0) : nil)
}

@Suite("Category tree rules")
struct CategoryRulesTests {
    let transport = category(nil, key: "transport")
    let salary = category(nil, kind: .income, key: "salary")
    var fuel: Category { category(nil, parent: transport.id, key: "fuel") }

    @Test func aTopLevelCategoryIsFine() throws {
        try category().check(among: [transport])
    }

    @Test func aSubcategoryWithItsParentsKindIsFine() throws {
        try category(parent: transport.id).check(among: [transport])
    }

    @Test func aNewCategoryNeedsAName() {
        #expect(throws: CategoryError.nameRequired) { try category("  ").check(among: []) }
    }

    @Test func aDefaultCategoryMayKeepNoName() throws {
        var moved = transport
        moved.position = 4
        try moved.check(among: [transport])
    }

    @Test func theKindNeverChanges() {
        let income = Category(
            id: transport.id, parentID: nil, kind: .income, key: "transport", name: nil,
            position: 0, archivedAt: nil)
        #expect(throws: CategoryError.kindChanged) { try income.check(among: [transport]) }
    }

    @Test func aSubcategoryHasItsParentsKind() {
        #expect(throws: CategoryError.kindMismatchParent) {
            try category(parent: salary.id).check(among: [salary])
        }
    }

    @Test func theParentMustExist() {
        #expect(throws: CategoryError.parentNotFound) {
            try category(parent: UUID()).check(among: [transport])
        }
    }

    @Test(arguments: ["underASubcategory", "parentWithChildrenMovedDown", "ownParent"])
    func theTreeHasAtMostTwoLevels(_ shape: String) {
        let fuel = fuel
        #expect(throws: CategoryError.tooDeep) {
            switch shape {
            case "underASubcategory":
                try category(parent: fuel.id).check(among: [transport, fuel])
            case "parentWithChildrenMovedDown":
                let groceries = category(nil, key: "groceries")
                var moved = transport
                moved.parentID = groceries.id
                try moved.check(among: [transport, fuel, groceries])
            default:
                var own = transport
                own.parentID = transport.id
                try own.check(among: [transport])
            }
        }
    }

    @Test(arguments: [("  Pizza ", "Pizza"), ("   ", nil), (nil, nil)] as [(String?, String?)])
    func namesAreTrimmed(raw: String?, clean: String?) {
        #expect(Category.cleanName(raw) == clean)
    }
}

@Suite("Classifying a movement")
struct ClassificationTests {
    let groceries = category(nil, key: "groceries")
    let salary = category(nil, kind: .income, key: "salary")

    @Test(arguments: [
        (SplitKind.expense, CategoryKind.expense), (.refund, .expense), (.income, .income),
    ])
    func aCategoryFitsItsSplitKind(kind: SplitKind, categoryKind: CategoryKind) throws {
        try split("-1.20", kind: kind).checkCategory(category(kind: categoryKind))
    }

    @Test(arguments: [
        (SplitKind?.some(.expense), CategoryKind.income),
        (.income, .expense), (.transfer, .expense), (nil, .expense),
    ])
    func aCategoryOfTheWrongKindIsRefused(kind: SplitKind?, categoryKind: CategoryKind) {
        #expect(throws: ClassificationError.categoryDoesNotFitKind) {
            try split("-1.20", kind: kind).checkCategory(category(kind: categoryKind))
        }
    }

    @Test(arguments: [SplitKind?.none, .expense, .income, .transfer, .refund])
    func noCategoryAlwaysFits(kind: SplitKind?) throws {
        try split("-1.20", kind: kind).checkCategory(nil)
    }

    @Test func theOnlySplitBecomesTheUsers() throws {
        let block = coffee()

        let splits = try block.classified(as: .expense, category: groceries)

        #expect(splits.count == 1)
        let classified = try #require(splits.first)
        #expect(classified.id == block.splits[0].id)
        #expect(classified.amount == block.splits[0].amount)
        #expect(classified.kind == .expense)
        #expect(classified.categoryID == groceries.id)
        #expect(classified.classifiedBy == .user)
    }

    @Test func aWrongCategoryIsRefused() {
        #expect(throws: ClassificationError.categoryDoesNotFitKind) {
            try coffee().classified(as: .expense, category: salary)
        }
    }

    @Test func aMovementInSeveralSplitsIsNotClassifiedAtOnce() {
        var block = coffee(amount: "-202.00")
        block.splits = [split("-200"), split("-2.00")]
        #expect(throws: ClassificationError.severalSplits) {
            try block.classified(as: .expense, category: groceries)
        }
    }
}

@Suite("Category tree")
struct CategoryTreeTests {
    @Test func rootsAndChildrenComeByPositionWithoutArchivedOnes() {
        let home = category("Casa", position: 1)
        let food = category("Cibo", position: 0)
        let rent = category("Affitto", parent: home.id, position: 1)
        let bills = category("Bollette", parent: home.id, position: 0)
        let old = category("Vecchia", parent: home.id, position: 2, archived: true)
        let salary = category("Stipendio", kind: .income)

        let tree = CategoryTree([rent, home, salary, old, bills, food])

        #expect(tree.roots(.expense).map(\.name) == ["Cibo", "Casa"])
        #expect(tree.children(of: home).map(\.name) == ["Bollette", "Affitto"])
        #expect(tree.children(of: home, archived: true).map(\.name) == ["Vecchia"])
        #expect(tree.roots(.income).map(\.name) == ["Stipendio"])
        #expect(tree[rent.id] == rent)
    }

    @Test func aNewCategoryGoesAfterItsSiblings() {
        let home = category("Casa", position: 3)
        let tree = CategoryTree([home, category("Affitto", parent: home.id, position: 5)])

        #expect(tree.nextPosition(under: nil, kind: .expense) == 4)
        #expect(tree.nextPosition(under: home.id, kind: .expense) == 6)
        #expect(tree.nextPosition(under: nil, kind: .income) == 0)
    }
}

@Suite("Category look choices")
struct CategoryLookChoicesTests {
    private func look(
        _ category: Category, symbol: String? = nil, color: String? = nil
    ) -> Category {
        var changed = category
        changed.symbol = symbol
        changed.color = color
        return changed
    }

    @Test func nothingChosenFallsBackToTheKeysDefaultThenTheParents() {
        let home = category(nil, key: "home")
        let rent = category(nil, parent: home.id, key: "rent")
        let mine = category("Box", parent: home.id)

        let tree = CategoryTree([home, rent, mine])

        #expect(
            tree.lookChoices(of: rent.id)?.symbol == [
                .defaultOf(key: "rent"), .defaultOf(key: "home"),
            ])
        #expect(
            tree.lookChoices(of: rent.id)?.color == [
                .defaultOf(key: "rent"), .defaultOf(key: "home"),
            ])
        #expect(tree.lookChoices(of: mine.id)?.symbol == [.defaultOf(key: "home")])
        #expect(tree.lookChoices(of: home.id)?.kind == .expense)
    }

    @Test func aRecolouredGroupRecoloursItsChildrenButEachKeepsItsSymbol() {
        let home = look(category(nil, key: "home"), symbol: "sofa", color: "mint")
        let rent = category(nil, parent: home.id, key: "rent")
        let mine = category("Box", parent: home.id)

        let tree = CategoryTree([home, rent, mine])

        #expect(tree.lookChoices(of: rent.id)?.color.first == .chosen("mint"))
        #expect(tree.lookChoices(of: rent.id)?.symbol.first == .defaultOf(key: "rent"))
        #expect(tree.lookChoices(of: mine.id)?.symbol.first == .chosen("sofa"))
        #expect(tree.lookChoices(of: mine.id)?.color.first == .chosen("mint"))
    }

    @Test func aChildsOwnChoiceComesFirst() {
        let home = look(category(nil, key: "home"), symbol: "sofa", color: "mint")
        let rent = look(category(nil, parent: home.id, key: "rent"), symbol: "key", color: "rose")

        let choices = CategoryTree([home, rent]).lookChoices(of: rent.id)

        #expect(
            choices?.symbol == [
                .chosen("key"), .defaultOf(key: "rent"), .chosen("sofa"), .defaultOf(key: "home"),
            ])
        #expect(
            choices?.color == [
                .chosen("rose"), .chosen("mint"), .defaultOf(key: "rent"), .defaultOf(key: "home"),
            ])
    }

    @Test func aMissingCategoryHasNoChoices() {
        #expect(CategoryTree([]).lookChoices(of: UUID()) == nil)
    }
}

@Suite("Mutation targets")
struct MutationTargetTests {
    @Test func movementEditsTargetTheMovementAndCategoryEditsTheCategory() {
        let movementID = UUID()
        let pizza = category()

        #expect(
            Mutation.setTitle(id: UUID(), movementID: movementID, title: nil).target
                == .movement(movementID))
        let upsert = Mutation.upsertCategory(id: UUID(), category: pizza)
        #expect(upsert.target == .category(pizza.id))
        #expect(upsert.movementID == nil)
    }

    @Test func aCategoryEditLeavesMovementBlocksAlone() {
        let block = coffee()
        #expect(block.applying(.upsertCategory(id: UUID(), category: category())) == block)
    }
}
