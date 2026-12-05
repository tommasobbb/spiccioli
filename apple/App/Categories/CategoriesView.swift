import SpiccioliCore
import SwiftUI

/// A category to open (a typed value: the Tu stack also opens movements by UUID).
struct CategoryRoute: Hashable {
    let categoryID: UUID
}

/// The category tree of one kind, opened from Tu. Tap a category to open it and see its
/// subcategories; swipe it to edit (rename, move) or archive it. Main categories are reordered
/// with the tree closed (Modifica on the iPhone), subcategories in their parent's page.
struct CategoriesView: View {
    let model: CategoriesModel
    @State private var kind = CategoryKind.expense
    @State private var expanded: Set<UUID> = []
    @State private var adding = false
    @State private var addingUnder: Category?
    @State private var opened: UUID?
    @State private var showingArchived = false
    #if os(iOS)
        @State private var editMode = EditMode.inactive
    #endif

    var body: some View {
        let roots = model.tree.roots(kind)
        List {
            PillSegmented(selection: $kind, options: CategoryKind.allCases) { $0.label }
                .bareRow()
            if let message = model.message {
                Banner(problem: message).bareRow()
            }
            Section {
                ForEach(roots) { root in
                    rootRow(root)
                    if expanded.contains(root.id) {
                        ForEach(model.tree.children(of: root)) { childRow($0) }
                        addSubcategoryRow(under: root)
                    }
                }
                // Each main category is one row only while the tree is closed.
                .onMove(
                    perform: expanded.isEmpty ? { model.reorder(roots, from: $0, to: $1) } : nil)
            }
            .designRow()
            Section {
                Text("Tocca per aprire, scorri per modificare o archiviare.")
                    .typeStyle(.caption)
                    .frame(maxWidth: .infinity)
                    .bareRow()
                Button("Nuova categoria", systemImage: "plus") {
                    addingUnder = nil
                    adding = true
                }
                .buttonStyle(.dashed)
                .bareRow()
                archivedToggle
            }
            archivedSection
        }
        .designList()
        .screenTitle("Categorie", sparkle: true)
        .onDisappear { model.message = nil }  // the model outlives the screen: no stale notes
        .navigationDestination(for: CategoryRoute.self) { route in
            CategoryDetailView(model: model, id: route.categoryID)
        }
        .navigationDestination(item: $opened) { id in
            CategoryDetailView(model: model, id: id)
        }
        #if os(iOS)
            .environment(\.editMode, $editMode)
            .toolbar {
                Button(editMode.isEditing ? "Fine" : "Modifica") {
                    withAnimation {
                        expanded = []  // drag works on a closed tree
                        editMode = editMode.isEditing ? .inactive : .active
                    }
                }
            }
        #endif
        .newCategoryAlert(isPresented: $adding) { name in
            model.create(name: name, kind: kind, under: addingUnder)
        }
    }

    /// A main category: its badge, name and subcategories; tap to open or close it.
    private func rootRow(_ root: Category) -> some View {
        let children = model.tree.children(of: root)
        let isOpen = expanded.contains(root.id)
        return Button {
            withAnimation(.snappy) {
                if isOpen { expanded.remove(root.id) } else { expanded.insert(root.id) }
            }
        } label: {
            HStack(spacing: Spacing.medium) {
                CategoryBadge(look: model.look(of: root.id) ?? .unclassified)
                VStack(alignment: .leading, spacing: 2) {
                    Text(root.displayName).typeStyle(.strong)
                    Text(
                        children.isEmpty
                            ? "Nessuna sottocategoria"
                            : children.map(\.displayName).joined(separator: ", ")
                    )
                    .typeStyle(.caption)
                    .lineLimit(1)
                }
                Spacer(minLength: Spacing.small)
                if !isEditing { Chevron(open: isOpen) }
            }
            .foregroundStyle(Palette.ink)
            .padding(.vertical, Spacing.tight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button("Modifica", systemImage: "pencil") { opened = root.id }
                .tint(Palette.accent)
            archiveButton(root)
        }
        .contextMenu {
            Button("Modifica", systemImage: "pencil") { opened = root.id }
            Button("Nuova sottocategoria", systemImage: "plus") {
                addingUnder = root
                adding = true
            }
            Button("Archivia", systemImage: "archivebox") { model.setArchived(root, true) }
        }
    }

    /// A subcategory under its open parent, indented like a tree: tap to edit it.
    private func childRow(_ child: Category) -> some View {
        NavigationLink(value: CategoryRoute(categoryID: child.id)) {
            Text(child.displayName).typeStyle(.body).foregroundStyle(Palette.ink)
        }
        .padding(.leading, Self.indent)
        .swipeActions { archiveButton(child) }
    }

    private func addSubcategoryRow(under root: Category) -> some View {
        Button {
            addingUnder = root
            adding = true
        } label: {
            // An HStack, not a Label: a List gives a Label's icon a wide column of its own.
            HStack(spacing: 6) {
                Image(systemName: "plus").fontWeight(.bold)
                Text("Sottocategoria")
            }
            .font(AppFont.text(15, weight: .bold))
            .foregroundStyle(Palette.accentText)
        }
        .buttonStyle(.plain)
        .padding(.leading, Self.indent)
    }

    /// "2 categorie archiviate": tap to see them and bring one back.
    @ViewBuilder private var archivedToggle: some View {
        let count = archived.count
        if count > 0 {
            Button {
                withAnimation(.snappy) { showingArchived.toggle() }
            } label: {
                Text(count == 1 ? "1 categoria archiviata" : "\(count) categorie archiviate")
                    .typeStyle(.caption)
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .bareRow()
        }
    }

    @ViewBuilder private var archivedSection: some View {
        if showingArchived, !archived.isEmpty {
            Section {
                ForEach(archived) { category in
                    HStack(spacing: Spacing.medium) {
                        Text(category.displayName).typeStyle(.strong)
                        Spacer()
                        Button("Ripristina") { model.setArchived(category, false) }
                            .buttonStyle(.ghost(.small))
                    }
                }
            }
            .designRow()
        }
    }

    private var archived: [Category] {
        model.tree.all.filter { $0.kind == kind && $0.isArchived }
    }

    private var isEditing: Bool {
        #if os(iOS)
            editMode.isEditing
        #else
            false
        #endif
    }

    /// The badge's width plus the gap after it: subcategories line up with their parent's name.
    private static let indent: CGFloat = 54

    private func archiveButton(_ category: Category) -> some View {
        Button("Archivia", systemImage: "archivebox") { model.setArchived(category, true) }
            .tint(Palette.attention)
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
                Text(message).typeStyle(.caption)
            }
            Section {
                NavigationLink {
                    CategoryLookView(model: model, id: id)
                } label: {
                    HStack(spacing: Spacing.medium) {
                        CategoryBadge(look: model.look(of: id) ?? .unclassified, size: .small)
                        Text("Icona e colore")
                    }
                }
            }
            Section {
                TextField(category.defaultName ?? "Nome", text: $name)
                    .onSubmit { model.rename(id, to: name) }
            } header: {
                Text("Nome").typeStyle(.label)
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
                Section {
                    ForEach(children) { child in
                        NavigationLink(
                            child.displayName, value: CategoryRoute(categoryID: child.id)
                        )
                        .swipeActions {
                            Button("Archivia", systemImage: "archivebox") {
                                model.setArchived(child, true)
                            }
                            .tint(Palette.attention)
                        }
                    }
                    .onMove { model.reorder(children, from: $0, to: $1) }
                    Button("Aggiungi sottocategoria", systemImage: "plus") { adding = true }
                } header: {
                    Text("Sottocategorie").typeStyle(.label)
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
        .typeStyle(.body)
        .designList()
        .screenTitle(category.displayName)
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
