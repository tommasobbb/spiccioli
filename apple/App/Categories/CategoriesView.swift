import SpiccioliCore
import SwiftUI

/// A category to open (a typed value: the Tu stack also opens movements by UUID).
struct CategoryRoute: Hashable {
    let categoryID: UUID
}

/// The category tree of one kind: reorder, archive, add; tap one to rename or move it.
struct CategoriesView: View {
    let model: CategoriesModel
    let rules: RulesModel
    @State private var kind = CategoryKind.expense
    @State private var adding = false

    var body: some View {
        NavigationStack {
            List {
                Picker("Natura", selection: $kind) {
                    ForEach(CategoryKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                Section {
                    let roots = model.tree.roots(kind)
                    ForEach(roots) { root in
                        NavigationLink(value: CategoryRoute(categoryID: root.id)) {
                            CategoryRow(category: root, children: model.tree.children(of: root))
                        }
                        .swipeActions { archiveButton(root) }
                    }
                    .onMove { model.reorder(roots, from: $0, to: $1) }
                }
                archivedSection
            }
            .navigationTitle("Categorie")
            .navigationDestination(for: CategoryRoute.self) { route in
                CategoryDetailView(model: model, id: route.categoryID)
            }
            .toolbar {
                #if os(iOS)
                    EditButton()  // drag to reorder; on the Mac dragging works without it
                #endif
                Button("Nuova categoria", systemImage: "plus") { adding = true }
                NavigationLink {
                    RulesView(model: rules, categories: model)
                } label: {
                    Label("Regole", systemImage: "wand.and.stars")
                }
            }
            .newCategoryAlert(isPresented: $adding) { name in
                model.create(name: name, kind: kind, under: nil)
            }
        }
    }

    @ViewBuilder
    private var archivedSection: some View {
        let archived = model.tree.all.filter { $0.kind == kind && $0.isArchived }
        if !archived.isEmpty {
            Section("Archiviate") {
                ForEach(archived) { category in
                    HStack {
                        Text(category.displayName).foregroundStyle(.secondary)
                        Spacer()
                        Button("Ripristina") { model.setArchived(category, false) }
                    }
                }
            }
        }
    }

    private func archiveButton(_ category: Category) -> some View {
        Button("Archivia", systemImage: "archivebox") { model.setArchived(category, true) }
            .tint(.orange)
    }
}

private struct CategoryRow: View {
    let category: Category
    let children: [Category]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(category.displayName)
            if !children.isEmpty {
                Text(children.map(\.displayName).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// One category: rename it, move it, and manage its subcategories.
struct CategoryDetailView: View {
    let model: CategoriesModel
    let id: UUID
    @State private var name = ""
    @State private var adding = false

    var body: some View {
        if let category = model.category(id: id) {
            form(for: category)
        } else {
            ContentUnavailableView("Categoria non più disponibile", systemImage: "folder")
        }
    }

    private func form(for category: Category) -> some View {
        let children = model.tree.children(of: category)
        return Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section("Nome") {
                TextField(category.defaultName ?? "Nome", text: $name)
                    .onSubmit { model.rename(id, to: name) }
            }
            Section {
                Picker(
                    "Dentro",
                    selection: Binding(
                        get: { category.parentID },
                        set: { model.move(category, under: model.category(id: $0)) })
                ) {
                    Text("Nessuna (principale)").tag(UUID?.none)
                    ForEach(model.possibleParents(for: category)) { parent in
                        Text(parent.displayName).tag(UUID?.some(parent.id))
                    }
                }
                .disabled(!children.isEmpty)  // two levels at most
            } footer: {
                if !children.isEmpty { Text("Ha delle sottocategorie: resta principale.") }
            }
            if category.parentID == nil {
                Section("Sottocategorie") {
                    ForEach(children) { child in
                        NavigationLink(
                            child.displayName, value: CategoryRoute(categoryID: child.id)
                        )
                        .swipeActions {
                            Button("Archivia", systemImage: "archivebox") {
                                model.setArchived(child, true)
                            }
                            .tint(.orange)
                        }
                    }
                    .onMove { model.reorder(children, from: $0, to: $1) }
                    Button("Aggiungi sottocategoria", systemImage: "plus") { adding = true }
                }
            }
            Section {
                Button(category.isArchived ? "Ripristina" : "Archivia") {
                    model.setArchived(category, !category.isArchived)
                }
            } footer: {
                Text("Archiviata non si può più scegliere, ma i movimenti che la usano la tengono.")
            }
        }
        .navigationTitle(category.displayName)
        .onAppear { name = category.displayName }
        .onDisappear { model.rename(id, to: name) }  // going back also saves the name
        .newCategoryAlert(isPresented: $adding) { name in
            model.create(name: name, kind: category.kind, under: category)
        }
    }
}

extension View {
    /// Asks for a name; `create` gets it when the user confirms.
    func newCategoryAlert(isPresented: Binding<Bool>, create: @escaping (String) -> Void)
        -> some View
    {
        modifier(NewCategoryAlert(isPresented: isPresented, create: create))
    }
}

private struct NewCategoryAlert: ViewModifier {
    @Binding var isPresented: Bool
    let create: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("Nuova categoria", isPresented: $isPresented) {
            TextField("Nome", text: $name)
            Button("Annulla", role: .cancel) { name = "" }
            Button("Aggiungi") {
                create(name)
                name = ""
            }
        }
    }
}
