import Foundation

/// The categories "Spesa rapida" offers as one-tap chips: the ones I last gave to movements I
/// typed by hand (the coffee, the parking), most recent first, then the top categories in their
/// order until there are enough. Archived categories are never offered.
public enum RecentCategories {
    public static func suggested(
        _ kind: CategoryKind, blocks: [MovementBlock], tree: CategoryTree, limit: Int = 3
    ) -> [Category] {
        let typed = blocks.filter { $0.movement.origin == .manual && $0.movement.mergedInto == nil }
            .sorted {
                ($0.movement.date, $0.movement.createdAt) > (
                    $1.movement.date, $1.movement.createdAt
                )
            }
        let recent = typed.lazy.flatMap(\.splits).filter { $0.classifiedBy == .user }
            .compactMap(\.categoryID).compactMap { tree[$0] }
        var picked: [Category] = []
        for candidate in Array(recent) + tree.roots(kind) where picked.count < limit {
            guard candidate.kind == kind, !candidate.isArchived,
                !picked.contains(where: { $0.id == candidate.id })
            else { continue }
            picked.append(candidate)
        }
        return picked
    }
}
