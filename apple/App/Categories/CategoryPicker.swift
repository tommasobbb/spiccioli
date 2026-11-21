import SpiccioliCore
import SwiftUI

/// Pick a category of one kind, or none. Archived categories are not offered.
struct CategoryPicker: View {
    let categories: CategoriesModel
    let kind: CategoryKind
    let selected: UUID?
    let onPick: (Category?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            row("Nessuna categoria", id: nil) { onPick(nil) }
            ForEach(categories.tree.roots(kind)) { root in
                Section {
                    row(root.displayName, id: root.id) { onPick(root) }
                    ForEach(categories.tree.children(of: root)) { child in
                        row(child.displayName, id: child.id) { onPick(child) }
                            .padding(.leading)
                    }
                }
            }
        }
        .navigationTitle("Categoria")
    }

    private func row(_ title: String, id: UUID?, pick: @escaping () -> Void) -> some View {
        Button {
            pick()
            dismiss()
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                if id == selected { Image(systemName: "checkmark") }
            }
        }
    }
}
