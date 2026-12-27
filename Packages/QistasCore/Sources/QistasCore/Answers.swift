import Foundation

/// One thing a message can be, in everyday words. The budget part behind it is filled in
/// for the person, so they never have to know what a "bucket" is.
public struct AnswerOption: Hashable, Identifiable, Sendable {
    public var title: String
    public var category: String
    public var bucket: Bucket
    /// SF Symbol name.
    public var symbol: String

    public init(_ title: String, category: String? = nil, _ bucket: Bucket, symbol: String = "tag") {
        self.title = title
        self.category = category ?? title
        self.bucket = bucket
        self.symbol = symbol
    }

    public var id: String { title }

    public static let trustCategory = "أمانة"

    /// For a message that is not about the person's money at all. It is dropped, not filed.
    public static let notMoneyCategory = "مو عملية"

    public static let salaryCategory = "راتب"

    static let shop: [AnswerOption] = [
        AnswerOption("قهوة", .daily, symbol: "cup.and.saucer"),
        AnswerOption("مطعم", category: "مطاعم", .daily, symbol: "fork.knife"),
        AnswerOption("توصيل أكل", .daily, symbol: "bag"),
        AnswerOption("بقالة", .daily, symbol: "cart"),
        AnswerOption("صيدلية", .daily, symbol: "cross.case"),
        AnswerOption("بنزين", .obligation, symbol: "fuelpump"),
        AnswerOption("ملابس", .wish, symbol: "tshirt"),
        AnswerOption("ترفيه", .wish, symbol: "gamecontroller"),
        AnswerOption("اشتراك", category: "اشتراكات", .obligation, symbol: "arrow.triangle.2.circlepath"),
        AnswerOption("قسط", category: Categorizer.installments, .obligation, symbol: "calendar"),
        AnswerOption("فاتورة", category: "فواتير", .obligation, symbol: "doc.text"),
    ]

    static let moneyIn: [AnswerOption] = [
        AnswerOption("رجّع لي حصته", category: "قسمة فاتورة", .reimbursement, symbol: "arrow.uturn.backward"),
        AnswerOption("فلوس لي", category: "دخل إضافي", .income, symbol: "banknote"),
        AnswerOption("راتبي", category: salaryCategory, .income, symbol: "calendar.badge.checkmark"),
        AnswerOption("هدية", category: "هدايا", .income, symbol: "gift"),
        AnswerOption("أمانة أسدد عنها", category: trustCategory, .ignored, symbol: "hand.raised"),
        AnswerOption("رجّع سلفة", category: "سلفة", .ignored, symbol: "person.2"),
        AnswerOption("من حسابي الثاني", category: "تحويل بين حساباتك", .transfer, symbol: "arrow.left.arrow.right"),
    ]

    static let moneyOut: [AnswerOption] = [
        AnswerOption("حصتي من فاتورة", category: "قسمة فاتورة", .daily, symbol: "person.2"),
        AnswerOption("شي اشتريته", category: "حوالات", .daily, symbol: "bag"),
        AnswerOption("للأهل", category: "مصروف الأهل", .obligation, symbol: "house"),
        AnswerOption("إيجار", .obligation, symbol: "key"),
        AnswerOption("سلّفته", category: "سلفة", .ignored, symbol: "arrow.uturn.backward"),
        AnswerOption("دفعتها عن أحد", category: trustCategory, .ignored, symbol: "hand.raised"),
        AnswerOption("لحسابي الثاني", category: "تحويل بين حساباتك", .transfer, symbol: "arrow.left.arrow.right"),
    ]

    /// The choices for a message, with the person's own words added at the end.
    /// - Parameter own: Answers they typed before and categories from their plan.
    public static func options(for kind: TransactionKind, own: [AnswerOption] = []) -> [AnswerOption] {
        let base: [AnswerOption]
        switch kind {
        case .incomingTransfer: base = moneyIn
        case .outgoingTransfer: base = moneyOut
        default: base = shop
        }
        var seen = Set(base.map(\.category)).union(base.map(\.title))
        var extra: [AnswerOption] = []
        for option in own where !option.category.isEmpty && option.bucket.fits(kind.direction)
            && option.bucket != .ignored && option.bucket != .transfer {
            if seen.insert(option.category).inserted {
                extra.append(option)
            } else if option.bucket == .obligation, !(base + extra).contains(where: { $0.category == option.category && $0.bucket == .obligation }) {
                // A monthly meal plan is called "مطعم" too. Without its own answer the payment
                // would count as eating out, on top of the obligation.
                var fixed = option
                fixed.title += " (التزام)"
                extra.append(fixed)
            }
        }
        return base + extra
    }

    /// Finds the everyday word for something already filed: "مطاعم" → "مطعم".
    public static func title(category: String, bucket: Bucket, kind: TransactionKind) -> String {
        options(for: kind).first { $0.category == category && $0.bucket == bucket }?.title ?? category
    }
}

extension Bucket {
    /// Money that came in cannot be groceries, and money that went out cannot be income.
    public func fits(_ direction: MoneyDirection) -> Bool {
        switch self {
        case .income, .reimbursement: return direction != .outflow
        case .obligation, .daily, .wish, .savings: return direction != .inflow
        case .transfer, .ignored, .review: return true
        }
    }
}
