import Foundation

// Categories: the tree rules (the same the server checks) and which category fits a split.

/// Why a category cannot be written as asked. Raw values are the server's rejections.
public enum CategoryError: String, Error, Equatable, Sendable {
    /// At most a category and its subcategories.
    case tooDeep = "too_deep"
    /// The kind is fixed once the category exists.
    case kindChanged = "kind_changed"
    /// A subcategory has its parent's kind.
    case kindMismatchParent = "kind_mismatch_parent"
    /// Only default categories may go without a name.
    case nameRequired = "name_required"
    case parentNotFound = "parent_not_found"
}

/// Why a split cannot be classified as asked.
public enum ClassificationError: Error, Equatable, Sendable {
    /// Expense and refund may have an expense category, income an income one; transfer and
    /// "not classified yet" have none.
    case categoryDoesNotFitKind
    /// A movement split into several pieces is classified piece by piece (split editor).
    case severalSplits
}

extension SplitKind {
    /// The kind of category a split of this kind may have; nil: it has no category.
    public var categoryKind: CategoryKind? {
        switch self {
        case .expense, .refund: .expense
        case .income: .income
        case .transfer: nil
        }
    }
}

extension Category {
    /// Names are trimmed; an empty name is no name.
    public static func cleanName(_ name: String?) -> String? {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Check this category as the new value of itself among `categories` (the current ones).
    public func check(among categories: [Category]) throws(CategoryError) {
        let previous = categories.first { $0.id == id }
        guard Self.cleanName(name) != nil || previous?.key != nil else { throw .nameRequired }
        if let previous, previous.kind != kind { throw .kindChanged }
        guard let parentID else { return }
        guard let parent = categories.first(where: { $0.id == parentID }) else {
            throw .parentNotFound
        }
        let hasChildren = categories.contains { $0.parentID == id }
        guard parent.id != id, parent.parentID == nil, !hasChildren else { throw .tooDeep }
        guard parent.kind == kind else { throw .kindMismatchParent }
    }
}

extension Split {
    /// Whether `category` fits this split's kind. No category always fits: "an expense, which
    /// one I'll say later" is a valid answer.
    public func checkCategory(_ category: Category?) throws(ClassificationError) {
        guard let category else { return }
        guard category.kind == kind?.categoryKind else { throw .categoryDoesNotFitKind }
    }
}

extension MovementBlock {
    /// The splits once the user says what this movement is: its only split takes `kind` and
    /// `category` (or, for a transfer, the account the money went to and, in another currency,
    /// what arrived there) and becomes the user's (rule 3). Several splits: use the split editor.
    public func classified(
        as kind: SplitKind?, category: Category?, transferAccountID: UUID? = nil,
        transferAmount: Decimal? = nil
    ) throws(ClassificationError) -> [Split] {
        guard splits.count == 1, var split = splits.first else { throw .severalSplits }
        split.kind = kind
        split.categoryID = category?.id
        split.transferAccountID = kind == .transfer ? transferAccountID : nil
        split.transferAmount = split.transferAccountID != nil ? transferAmount : nil
        if kind != .expense { split.advance = nil }  // an advance is only on an expense
        if kind != .refund {  // allocations and a sender only on a refund
            split.allocations = []
            split.personID = nil
        }
        split.classifiedBy = .user
        try split.checkCategory(category)
        return [split]
    }
}

/// Categories as a tree, in the order to show them: by position, then by id (stable).
public struct CategoryTree: Sendable {
    public let all: [Category]
    private let byID: [UUID: Category]

    public init(_ categories: [Category]) {
        all = categories.sorted {
            ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString)
        }
        byID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    public subscript(id: UUID) -> Category? { byID[id] }

    public func roots(_ kind: CategoryKind, archived: Bool = false) -> [Category] {
        all.filter { $0.parentID == nil && $0.kind == kind && $0.isArchived == archived }
    }

    public func children(of parent: Category, archived: Bool = false) -> [Category] {
        all.filter { $0.parentID == parent.id && $0.isArchived == archived }
    }

    /// Where a new category goes: after its siblings.
    public func nextPosition(under parentID: UUID?, kind: CategoryKind) -> Int {
        let siblings = all.filter { $0.parentID == parentID && $0.kind == kind }
        return (siblings.map(\.position).max() ?? -1) + 1
    }
}

/// Where a category's look comes from, best first: a value the user chose, or the default look of
/// a default category's key. The app takes the first one it can show (it may not know a symbol a
/// newer app chose) and else a neutral look for the kind.
public enum LookSource: Hashable, Sendable {
    case chosen(String)
    case defaultOf(key: String)
}

public struct CategoryLookChoices: Hashable, Sendable {
    public let symbol: [LookSource]
    public let color: [LookSource]
    public let kind: CategoryKind
}

extension CategoryTree {
    /// A subcategory's colour is its group's: its own choice, else its parent's choice, else the
    /// defaults. Its symbol is its own thing: its own choice, its own default, then the parent's.
    /// So a group recoloured recolours every child left alone, and each child keeps its icon.
    public func lookChoices(of id: UUID) -> CategoryLookChoices? {
        guard let category = self[id] else { return nil }
        let parent = category.parentID.flatMap { self[$0] }
        func chosen(_ value: String?) -> [LookSource] { value.map { [.chosen($0)] } ?? [] }
        func byDefault(_ category: Category?) -> [LookSource] {
            category?.key.map { [.defaultOf(key: $0)] } ?? []
        }
        return CategoryLookChoices(
            symbol: chosen(category.symbol) + byDefault(category) + chosen(parent?.symbol)
                + byDefault(parent),
            color: chosen(category.color) + chosen(parent?.color) + byDefault(category)
                + byDefault(parent),
            kind: category.kind)
    }
}
