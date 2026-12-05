import Foundation
import Observation
import SpiccioliCore
import SpiccioliStore

/// The user's categories as the local store has them (with this device's pending edits on top),
/// and editing them offline. One instance for the whole app: movements show and pick them too.
@Observable @MainActor
final class CategoriesModel {
    private(set) var tree = CategoryTree([])
    var message: String?
    private let store: LocalStore
    private let engine: SyncEngine

    init(store: LocalStore, engine: SyncEngine) {
        self.store = store
        self.engine = engine
    }

    func category(id: UUID?) -> Category? {
        id.flatMap { tree[$0] }
    }

    /// Follows the store for as long as the app runs.
    func observe() async {
        do {
            for try await categories in store.categoryUpdates() {
                tree = CategoryTree(categories)
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura delle categorie non riuscita."
        }
    }

    func create(name: String, kind: CategoryKind, under parent: Category?) {
        edit { try store.createCategory(name: name, kind: kind, parentID: parent?.id) }
    }

    /// By id: the screen may hold an older copy (e.g. just moved), the tree has the current one.
    func rename(_ id: UUID, to name: String) {
        guard let category = category(id: id) else { return }
        var renamed = category
        renamed.name = Category.cleanName(name)
        // A default category renamed to its own translated name keeps no name: it stays
        // translated in every language.
        if renamed.key != nil && renamed.name == category.defaultName { renamed.name = nil }
        guard renamed.name != category.name else { return }
        update(renamed)
    }

    /// Moves under another top-level category of the same kind (nil: to the top level), last.
    func move(_ category: Category, under parent: Category?) {
        guard parent?.id != category.parentID else { return }
        var moved = category
        moved.parentID = parent?.id
        moved.position = tree.nextPosition(under: parent?.id, kind: category.kind)
        update(moved)
    }

    /// Drag and drop among siblings: every sibling whose place changed gets its new position.
    func reorder(_ siblings: [Category], from source: IndexSet, to destination: Int) {
        var reordered = siblings
        reordered.move(fromOffsets: source, toOffset: destination)
        let changed: [Category] = reordered.enumerated().compactMap { position, category in
            guard category.position != position else { return nil }
            var moved = category
            moved.position = position
            return moved
        }
        guard !changed.isEmpty else { return }
        // The list shows the new order at once, as it drops the row: the store's answer comes a
        // moment later, and waiting for it makes the rows jump back and forth.
        let byID = Dictionary(uniqueKeysWithValues: changed.map { ($0.id, $0) })
        tree = CategoryTree(tree.all.map { byID[$0.id] ?? $0 })
        edit { try store.updateCategories(changed) }
    }

    /// The look the user chose; nil = the default for that field (by id: see `rename`).
    func setLook(_ id: UUID, symbol: String?, color: String?) {
        guard var changed = category(id: id) else { return }
        guard changed.symbol != symbol || changed.color != color else { return }
        changed.symbol = symbol
        changed.color = color
        update(changed)
    }

    func setArchived(_ category: Category, _ archived: Bool) {
        var changed = category
        changed.archivedAt = archived ? Date() : nil
        update(changed)
    }

    /// Top-level categories a category could move under: same kind, not itself.
    func possibleParents(for category: Category) -> [Category] {
        tree.roots(category.kind).filter { $0.id != category.id }
    }

    private func update(_ category: Category) {
        do {
            try category.check(among: tree.all)
        } catch {
            message = error.message
            return
        }
        edit { try store.updateCategory(category) }
    }

    /// Saves locally (the screen updates at once), then tries to send it.
    private func edit(_ change: () throws -> Void) {
        do {
            try change()
            message = nil
        } catch {
            message = "Modifica non salvata."
            return
        }
        Task {
            if let note = await syncNote(engine, reportingUnreachable: false) { message = note }
        }
    }
}

extension CategoryError {
    var message: String {
        switch self {
        case .tooDeep: "Al massimo due livelli: categoria e sottocategoria."
        case .kindChanged: "Una categoria di spesa non può diventare di entrata, e viceversa."
        case .kindMismatchParent: "Una sottocategoria ha la stessa natura della sua categoria."
        case .nameRequired: "Serve un nome."
        case .parentNotFound: "La categoria di destinazione non c'è più."
        }
    }
}
