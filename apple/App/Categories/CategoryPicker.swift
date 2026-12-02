import SpiccioliCore
import SwiftUI

/// Pick a category of one kind, or none: the top categories in a grid, the chosen one's
/// subcategories as chips under it, then "Salva". Archived categories are not offered.
/// With `remember`, a card offers to make a rule for the counterparty too (off by default:
/// a rule at every choice would be too much).
struct CategoryPicker: View {
    let categories: CategoriesModel
    let kind: CategoryKind
    let selected: UUID?
    var title = "Categoria"
    /// "Amazon · -56,00 € · 26 nov": what is being classified.
    var subtitle: String?
    var remember: Remember?
    /// With what "Ricordalo" does, when it is on: it runs after the pick and returns its rule.
    let onPick: (Category?, (() -> UUID?)?) -> Void

    /// "Ricordalo per {name}": `save` makes the rule with the chosen category.
    struct Remember {
        let name: String
        let save: (Category?) -> UUID?
    }

    @State private var choice: UUID?
    @State private var remembering = false
    @Environment(\.dismiss) private var dismiss

    init(
        categories: CategoriesModel, kind: CategoryKind, selected: UUID?,
        title: String = "Categoria", subtitle: String? = nil, remember: Remember? = nil,
        onPick: @escaping (Category?, (() -> UUID?)?) -> Void
    ) {
        self.categories = categories
        self.kind = kind
        self.selected = selected
        self.title = title
        self.subtitle = subtitle
        self.remember = remember
        self.onPick = onPick
        _choice = State(initialValue: selected)
    }

    private static let grid = Array(
        repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 4)

    /// The top category the choice is in (itself, or its parent).
    private var chosenRoot: Category? {
        guard let category = categories.category(id: choice) else { return nil }
        return categories.category(id: category.parentID) ?? category
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.regular) {
                if let subtitle {
                    Text(subtitle).typeStyle(.caption).foregroundStyle(Palette.muted)
                }
                LazyVGrid(columns: Self.grid, spacing: 10) {
                    ForEach(categories.tree.roots(kind)) { root in
                        cell(root.displayName, look: categories.look(of: root.id), id: root.id)
                    }
                    cell("Nessuna", look: .unclassified, id: nil)
                }
                if let root = chosenRoot {
                    subcategories(of: root)
                }
                if let remember {
                    rememberCard(remember)
                }
                Button("Salva") { save() }
                    .buttonStyle(.primary(.regular, fullWidth: true))
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, Spacing.small)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle(title)
    }

    /// A badge and its name; the chosen one sits on white with a cobalt ring.
    private func cell(_ name: String, look: CategoryLook?, id: UUID?) -> some View {
        let isChosen = id == chosenRoot?.id && (id != nil || choice == nil)
        return Button {
            choice = id
        } label: {
            VStack(spacing: 6) {
                CategoryBadge(look: look ?? .unclassified)
                Text(name)
                    .font(AppFont.text(12, weight: .bold, relativeTo: .caption))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background {
                if isChosen {
                    RoundedRectangle(cornerRadius: Radius.small)
                        .fill(Palette.surface)
                        .strokeBorder(Palette.accentText, lineWidth: 2)
                }
            }
            .contentShape(.rect(cornerRadius: Radius.small))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// "Shopping ›" and its subcategories; tapping the chosen one again goes back to the parent.
    @ViewBuilder private func subcategories(of root: Category) -> some View {
        let children = categories.tree.children(of: root)
        if !children.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("\(root.displayName) ›").typeStyle(.label).foregroundStyle(Palette.muted)
                FlowLayout(spacing: Spacing.small) {
                    ForEach(children) { child in
                        Button {
                            choice = choice == child.id ? root.id : child.id
                        } label: {
                            Chip(
                                title: child.displayName,
                                style: choice == child.id ? .selected : .normal)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func rememberCard(_ remember: Remember) -> some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.accentText)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ricordalo per \(remember.name)").typeStyle(.strong)
                Text("Creo una regola: la prossima volta te la propongo io")
                    .typeStyle(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            Toggle("Ricordalo per \(remember.name)", isOn: $remembering)
                .labelsHidden()
                .tint(Palette.accent)
        }
        .card()
    }

    private func save() {
        let category = categories.category(id: choice)
        let save = remembering ? remember?.save : nil
        onPick(category, save.map { save in { save(category) } })
        dismiss()
    }
}

extension CategoryPicker.Remember {
    /// "Ricordalo" for a movement: a rule for its counterparty, or nil when it has none (the
    /// bank's description changes every time, a rule on it would not catch the next ones) or
    /// is not a kind with categories.
    @MainActor
    static func rule(for block: MovementBlock, as kind: SplitKind?, in rules: RulesModel) -> Self? {
        guard let kind, kind.categoryKind != nil, RulesModel.canRemember(block),
            let name = block.movement.counterparty
        else { return nil }
        return Self(name: name) { category in
            rules.remember(block, kind: kind, category: category)
        }
    }
}
