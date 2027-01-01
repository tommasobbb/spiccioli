import SpiccioliCore
import SwiftUI

/// The pastel and symbol of each category. The user may choose them (`Category.symbol`, `.color`,
/// synced); what is left unchosen comes from here: a default category's look by its key, else a
/// neutral one for its kind. Which choice wins, own or parent's, is the Core's
/// (`CategoryTree.lookChoices`); this file only knows what each name looks like.
extension CategoriesModel {
    func look(of categoryID: UUID?) -> CategoryLook? {
        guard let id = categoryID, let choices = tree.lookChoices(of: id) else { return nil }
        return CategoryLook(choices)
    }

    /// What a movement's badge shows: its category, or what it is when it has none.
    func look(of splits: [Split]) -> CategoryLook {
        guard let split = splits.first else { return .unclassified }
        if splits.count > 1 { return CategoryLook(neutral: "arrow.triangle.branch") }
        if let look = look(of: split.categoryID) { return look }
        switch split.kind {
        case .transfer: return .transfer
        case .refund: return CategoryLook(.lime, "arrow.uturn.backward")
        case .income: return CategoryLook(.lime, "arrow.down")
        case .expense: return CategoryLook(neutral: "tag")
        case nil: return .unclassified
        }
    }

    /// What a movement is, in a word or two: "Ristoranti e bar", "Giroconto", "Ripartito"; nil
    /// while not classified.
    func meaning(of splits: [Split]) -> String? {
        guard let split = splits.first else { return nil }
        if splits.count > 1 { return "Ripartito" }
        return category(id: split.categoryID)?.displayName ?? split.kind.map { Optional($0).label }
    }

    /// Keys as in Localizable.xcstrings ("category.<key>").
    nonisolated static let defaults: [String: LookParts] = [
        "groceries": LookParts(.lime, "cart"),
        "eating_out": LookParts(.peach, "fork.knife"),
        "meal_vouchers": LookParts(.peach, "ticket"),
        "home": LookParts(.cobalt, "house"),
        "rent": LookParts(.cobalt, "house"),
        "home_maintenance": LookParts(.cobalt, "hammer"),
        "utilities": LookParts(.mint, "bolt"),
        "health": LookParts(.mint, "cross.case"),
        "transport": LookParts(.butter, "tram"),
        "public_transport": LookParts(.butter, "tram"),
        "fuel": LookParts(.butter, "fuelpump"),
        "car": LookParts(.butter, "car"),
        "education": LookParts(.butter, "book"),
        "travel": LookParts(.cobalt, "airplane"),
        "leisure": LookParts(.lilac, "heart"),
        "sport": LookParts(.lilac, "figure.run"),
        "subscriptions": LookParts(.lilac, "play.rectangle"),
        "shopping": LookParts(.rose, "bag"),
        "clothing": LookParts(.rose, "tshirt"),
        "electronics": LookParts(.rose, "laptopcomputer"),
        "gifts": LookParts(.rose, "gift"),
        "bank_fees": LookParts(.cobalt, "building.columns"),
        "taxes": LookParts(.cobalt, "doc.text"),
        "taxes_fees": LookParts(.cobalt, "doc.text"),
        "other_expense": LookParts(.lilac, "ellipsis"),
        "salary": LookParts(.lime, "arrow.down"),
        "interest": LookParts(.lime, "percent"),
        "other_income": LookParts(.lime, "arrow.down"),
    ]

    static var defaultLooks: [String: CategoryLook] {
        defaults.mapValues { CategoryLook($0.pastel, $0.symbol) }
    }
}

/// A look as names, before it becomes colours.
struct LookParts: Hashable {
    let pastel: CategoryPastel
    let symbol: String

    init(_ pastel: CategoryPastel, _ symbol: String) {
        self.pastel = pastel
        self.symbol = symbol
    }

    /// No choice and no default key: a user-made top category.
    static func neutral(_ kind: CategoryKind) -> LookParts {
        kind == .income ? LookParts(.lime, "arrow.down") : LookParts(.cobalt, "tag")
    }
}

extension CategoryLook {
    /// Each field from its first source this app can show: a name it does not know (chosen on
    /// a newer app) is skipped like no choice at all.
    init(_ choices: CategoryLookChoices) {
        let neutral = LookParts.neutral(choices.kind)
        let symbol = choices.symbol.lazy.compactMap { source -> String? in
            switch source {
            case .chosen(let name): CategorySymbols.known.contains(name) ? name : nil
            case .defaultOf(let key): CategoriesModel.defaults[key]?.symbol
            }
        }.first
        let pastel = choices.color.lazy.compactMap { source -> CategoryPastel? in
            switch source {
            case .chosen(let name): CategoryPastel(name: name)
            case .defaultOf(let key): CategoriesModel.defaults[key]?.pastel
            }
        }.first
        self.init(pastel ?? neutral.pastel, symbol ?? neutral.symbol)
    }
}

extension CategoryPastel {
    /// What is stored and synced (`Category.color`): never rename one.
    var name: String {
        switch self {
        case .cobalt: "cobalt"
        case .peach: "peach"
        case .lime: "lime"
        case .butter: "butter"
        case .mint: "mint"
        case .lilac: "lilac"
        case .rose: "rose"
        }
    }

    init?(name: String) {
        guard let pastel = Self.allCases.first(where: { $0.name == name }) else { return nil }
        self = pastel
    }

    /// For VoiceOver.
    var spokenName: String {
        switch self {
        case .cobalt: "Celeste"
        case .peach: "Corallo"
        case .lime: "Verde"
        case .butter: "Giallo"
        case .mint: "Acqua"
        case .lilac: "Viola"
        case .rose: "Rosa"
        }
    }
}

/// The symbols offered for a category, in groups. Names are stored and synced: never rename
/// one; removing one only makes the categories that use it fall back to their default.
enum CategorySymbols {
    struct Group: Identifiable {
        let title: String
        let symbols: [String]
        var id: String { title }
    }

    static let groups: [Group] = [
        Group(
            title: "Casa",
            symbols: [
                "house", "hammer", "bolt", "drop", "flame", "wifi", "sofa", "lightbulb",
                "wrench.and.screwdriver",
            ]),
        Group(
            title: "Cibo",
            symbols: [
                "cart", "basket", "fork.knife", "cup.and.saucer", "wineglass",
                "takeoutbag.and.cup.and.straw", "birthday.cake", "ticket",
            ]),
        Group(
            title: "Muoversi",
            symbols: [
                "tram", "bus", "car", "fuelpump", "bicycle", "scooter", "airplane", "parkingsign",
            ]),
        Group(
            title: "Persone e salute",
            symbols: [
                "cross.case", "pills", "heart", "figure.run", "dumbbell", "pawprint", "stroller",
                "scissors",
            ]),
        Group(
            title: "Svago e acquisti",
            symbols: [
                "bag", "tshirt", "gift", "laptopcomputer", "gamecontroller", "book", "music.note",
                "play.rectangle", "film", "camera",
            ]),
        Group(
            title: "Soldi e lavoro",
            symbols: [
                "building.columns", "doc.text", "percent", "creditcard", "banknote", "briefcase",
                "graduationcap", "chart.line.uptrend.xyaxis", "arrow.down", "eurosign",
            ]),
        Group(title: "Altro", symbols: ["tag", "star", "leaf", "umbrella", "ellipsis"]),
    ]

    /// What this app can show when another device chose it.
    static let known: Set<String> = Set(groups.flatMap(\.symbols))
}
