import SpiccioliCore
import SwiftUI

/// The pastel and symbol of each category. Appearance only, so it lives in the app, not in the data
/// model: a default category is known by its key; one of the user's takes its parent's look, else
/// a neutral one for its kind. (Choosing them by hand would need a field in the data model.)
extension CategoriesModel {
    func look(of categoryID: UUID?) -> CategoryLook? {
        guard var category = category(id: categoryID) else { return nil }
        while category.key == nil, let parent = self.category(id: category.parentID) {
            category = parent
        }
        if let key = category.key, let look = Self.defaultLooks[key] { return look }
        return category.kind == .income
            ? CategoryLook(.lime, "arrow.down") : CategoryLook(.cobalt, "tag")
    }

    /// What a movement's badge shows: its category, or what it is when it has none.
    func look(of splits: [Split]) -> CategoryLook {
        guard let split = splits.first else { return .unclassified }
        if splits.count > 1 { return CategoryLook(.cobalt, "arrow.triangle.branch") }
        if let look = look(of: split.categoryID) { return look }
        switch split.kind {
        case .transfer: return .transfer
        case .refund: return CategoryLook(.lime, "arrow.uturn.backward")
        case .income: return CategoryLook(.lime, "arrow.down")
        case .expense: return CategoryLook(.cobalt, "tag")
        case nil: return .unclassified
        }
    }

    /// Keys as in Localizable.xcstrings ("category.<key>").
    private static let defaultLooks: [String: CategoryLook] = [
        "groceries": CategoryLook(.lime, "cart"),
        "eating_out": CategoryLook(.peach, "fork.knife"),
        "meal_vouchers": CategoryLook(.peach, "ticket"),
        "home": CategoryLook(.cobalt, "house"),
        "rent": CategoryLook(.cobalt, "house"),
        "home_maintenance": CategoryLook(.cobalt, "hammer"),
        "utilities": CategoryLook(.mint, "bolt"),
        "health": CategoryLook(.mint, "cross.case"),
        "transport": CategoryLook(.butter, "tram"),
        "public_transport": CategoryLook(.butter, "tram"),
        "fuel": CategoryLook(.butter, "fuelpump"),
        "car": CategoryLook(.butter, "car"),
        "education": CategoryLook(.butter, "book"),
        "travel": CategoryLook(.cobalt, "airplane"),
        "leisure": CategoryLook(.lilac, "heart"),
        "sport": CategoryLook(.lilac, "figure.run"),
        "subscriptions": CategoryLook(.lilac, "play.rectangle"),
        "shopping": CategoryLook(.rose, "bag"),
        "clothing": CategoryLook(.rose, "tshirt"),
        "electronics": CategoryLook(.rose, "laptopcomputer"),
        "gifts": CategoryLook(.rose, "gift"),
        "bank_fees": CategoryLook(.cobalt, "building.columns"),
        "taxes": CategoryLook(.cobalt, "doc.text"),
        "taxes_fees": CategoryLook(.cobalt, "doc.text"),
        "other_expense": CategoryLook(.lilac, "ellipsis"),
        "salary": CategoryLook(.lime, "arrow.down"),
        "interest": CategoryLook(.lime, "percent"),
        "other_income": CategoryLook(.lime, "arrow.down"),
    ]
}
