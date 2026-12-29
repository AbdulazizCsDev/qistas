import Foundation
import SwiftData
import QistasCore

// Every stored property has a default value so the store can sync with
// CloudKit later without a migration.

@Model
final class PlanSettings {
    var salaryHalalas: Int = 0
    var payday: Int = 25
    /// Not used since spending became one weekly amount. Kept so older stores open.
    var dailyBudgetHalalas: Int = 0
    var savingsTargetHalalas: Int = 0
    /// Last digits of the main account (salary arrives here).
    var mainAccount: String = ""
    /// Last digits of the savings account.
    var savingsAccount: String = ""
    /// When weekly amounts began on this phone. Weeks that ended before are not asked about.
    var weeksSince: Date?
    /// What each salary sets aside for surprises, as "month start:halalas" with a space
    /// between amounts, oldest first. Empty until the person starts it.
    var fundRaw: String = ""

    init() {}

    var fundSettings: [SurpriseFund.Setting] {
        get {
            fundRaw.split(separator: " ").compactMap { part in
                let numbers = part.split(separator: ":").compactMap { Int($0) }
                guard numbers.count == 2 else { return nil }
                return .init(monthStart: Date(timeIntervalSince1970: Double(numbers[0])), amount: Money(halalas: numbers[1]))
            }
        }
        set { fundRaw = newValue.map { "\(Int($0.monthStart.timeIntervalSince1970)):\($0.amount.halalas)" }.joined(separator: " ") }
    }
}

enum ObligationSchedule: String, CaseIterable, Identifiable {
    case monthly       // شهري
    case installments  // أقساط لها عدد
    case lumpSum       // دفعة وحدة تغطي عدة شهور

    var id: String { rawValue }

    var arabicName: String {
        switch self {
        case .monthly: return "شهري"
        case .installments: return "أقساط"
        case .lumpSum: return "دفعة وحدة"
        }
    }

    /// What the amount field means for this kind of payment.
    var amountTitle: String {
        switch self {
        case .monthly: return "المبلغ بالشهر"
        case .installments: return "قيمة القسط"
        case .lumpSum: return "المبلغ كامل"
        }
    }

    var explanation: String {
        switch self {
        case .monthly: return "يتكرر كل شهر، مثل الإيجار أو الجوال."
        case .installments: return "قسط ثابت كل شهر لين تخلص الدفعات، مثل تابي أو تمارا."
        case .lumpSum: return "تدفعه مرة وحدة ويغطي كم شهر، مثل تأمين السيارة. قسطاس يوزعه على الشهور."
        }
    }
}

@Model
final class ObligationItem {
    var name: String = ""
    var category: String = ""
    var amountHalalas: Int = 0
    var scheduleRaw: String = ObligationSchedule.monthly.rawValue
    var installmentsLeft: Int = 0
    var coversMonths: Int = 1
    var createdAt: Date = Date()
    /// Lets a payment point at this obligation. Empty for ones made before that was possible.
    var uid: String = ""
    /// What the person said about it by hand, and when. It speaks for that salary month only.
    var markRaw: String = ""
    var markedAt: Date?

    init(name: String, category: String, amount: Money, schedule: ObligationSchedule, installmentsLeft: Int = 0, coversMonths: Int = 1) {
        self.name = name
        self.category = category
        self.amountHalalas = amount.halalas
        self.scheduleRaw = schedule.rawValue
        self.installmentsLeft = installmentsLeft
        self.coversMonths = coversMonths
        self.createdAt = Date()
        self.uid = UUID().uuidString
    }

    var stableID: String { uid.isEmpty ? "\(name)-\(createdAt.timeIntervalSince1970)" : uid }

    var mark: ObligationMark? {
        guard let kind = ObligationMark.Kind(rawValue: markRaw), let markedAt else { return nil }
        return ObligationMark(kind: kind, date: markedAt)
    }

    var schedule: ObligationSchedule { ObligationSchedule(rawValue: scheduleRaw) ?? .monthly }
    var amount: Money { Money(halalas: amountHalalas) }

    /// What this costs per month in the plan.
    var monthlyShare: Money {
        switch schedule {
        case .monthly: return amount
        case .installments: return installmentsLeft > 0 ? amount : .zero
        case .lumpSum: return amount / max(coversMonths, 1)
        }
    }

    var detail: String {
        switch schedule {
        case .monthly: return "شهري"
        case .installments: return installmentsLeft > 0 ? "أقساط، باقي \(installmentsLeft)" : "أقساط خلصت"
        case .lumpSum: return "دفعة \(amount.wholeText) لـ \(coversMonths) شهور"
        }
    }
}

@Model
final class GoalItem {
    var name: String = ""
    var targetHalalas: Int = 0
    var savedHalalas: Int = 0
    var priority: Int = 1
    var createdAt: Date = Date()

    init(name: String, target: Money, saved: Money = .zero, priority: Int) {
        self.name = name
        self.targetHalalas = target.halalas
        self.savedHalalas = saved.halalas
        self.priority = priority
        self.createdAt = Date()
    }

    var stableID: String { "\(name)-\(createdAt.timeIntervalSince1970)" }
}

@Model
final class TransactionItem {
    var date: Date = Date()
    var amountHalalas: Int = 0
    var feeHalalas: Int = 0
    var kindRaw: String = TransactionKind.manual.rawValue
    var bucketRaw: String = Bucket.daily.rawValue
    var category: String = ""
    var counterparty: String = ""
    var card: String = ""
    var fromAccount: String = ""
    var toAccount: String = ""
    var rawText: String = ""
    var needsReview: Bool = false
    var createdAt: Date = Date()
    /// The obligation the person chose for this payment, by its `uid`, or
    /// `ObligationPayment.belongsToNone`. Empty when nothing was chosen.
    var obligationID: String = ""
    /// What carries this payment, by `CoverSource`. Empty until the person said.
    var coverRaw: String = ""
    /// The part of it that the surprise fund paid. `coverRaw` speaks for the rest.
    var fundHalalas: Int = 0

    init(date: Date, amount: Money, kind: TransactionKind, bucket: Bucket, category: String, counterparty: String) {
        self.date = date
        self.amountHalalas = amount.halalas
        self.kindRaw = kind.rawValue
        self.bucketRaw = bucket.rawValue
        self.category = category
        self.counterparty = counterparty
        self.createdAt = Date()
    }

    var kind: TransactionKind { TransactionKind(rawValue: kindRaw) ?? .unknown }

    var bucket: Bucket {
        get { Bucket(rawValue: bucketRaw) ?? .ignored }
        set { bucketRaw = newValue.rawValue }
    }

    var amount: Money { Money(halalas: amountHalalas) }
    var total: Money { Money(halalas: amountHalalas + feeHalalas) }

    /// Whether money came in or went out. An unreadable message only says so once answered.
    var direction: MoneyDirection {
        guard kind == .unknown else { return kind.direction }
        switch bucket {
        case .income, .reimbursement: return .inflow
        case .daily, .obligation, .wish, .savings: return .outflow
        case .transfer, .ignored, .review: return .neutral
        }
    }

    /// Counts against the week, or came back to it.
    var isSpending: Bool { bucket == .daily || bucket == .wish || bucket == .reimbursement }

    /// What this takes from its week. Negative when it gave some back.
    var spent: Money { bucket == .reimbursement ? Money.zero - total : total - offWeek }

    /// Only spending can be carried by something else. A payment filed as anything else
    /// keeps what was chosen, in case it is filed back.
    var cover: CoverChoice {
        get {
            guard bucket == .daily || bucket == .wish else { return CoverChoice() }
            return CoverChoice(fund: min(Money(halalas: fundHalalas), total), rest: CoverSource(rawValue: coverRaw) ?? .week)
        }
        set {
            fundHalalas = newValue.fund.halalas
            coverRaw = newValue.rest.rawValue
        }
    }

    /// The person said what carries it, even if that is its own week.
    var isCoverAnswered: Bool { !coverRaw.isEmpty }

    /// The part its week does not carry.
    var offWeek: Money { cover.offWeek(of: total) }

    /// A salary, whether the message said so or the person did.
    var salaryPayment: SalaryPayment? {
        guard !needsReview, kind == .salary || (bucket == .income && category == AnswerOption.salaryCategory) else { return nil }
        return SalaryPayment(date: date, amount: amount)
    }

    /// Who this is from or to, for learning. nil when there is nothing to learn from.
    var learningKey: LearningKey? {
        LearningKey(kind: kind, counterparty: counterparty, rawText: rawText)
    }

    var isInstalment: Bool { category == Categorizer.installments || Categorizer.isInstalmentProvider(counterparty) }

    var title: String {
        if !counterparty.isEmpty { return counterparty }
        if !category.isEmpty { return category }
        return kind.arabicName
    }
}

/// What carries one payment: the surprise fund first, then one other place for the rest.
struct CoverChoice: Equatable {
    var fund: Money = .zero
    var rest: CoverSource = .week

    func offWeek(of total: Money) -> Money { rest == .week ? fund : total }
}

@Model
final class MerchantRuleItem {
    var keyword: String = ""
    var category: String = ""
    var bucketRaw: String = Bucket.daily.rawValue
    /// Empty for answers saved before scopes existed.
    var scopeRaw: String = ""

    init(_ rule: MerchantRule) {
        self.keyword = rule.keyword
        self.category = rule.category
        self.bucketRaw = rule.bucket.rawValue
        self.scopeRaw = rule.scope.rawValue
    }

    var rule: MerchantRule {
        MerchantRule(
            keyword: keyword,
            category: category,
            bucket: Bucket(rawValue: bucketRaw) ?? .daily,
            scope: RuleScope(rawValue: scopeRaw) ?? .any
        )
    }
}

/// Where the money left from one finished week went.
@Model
final class WeekDecisionItem {
    var weekStart: Date = Date()
    var weekEnd: Date = Date()
    var amountHalalas: Int = 0
    var choiceRaw: String = LeftoverChoice.savings.rawValue
    var decidedAt: Date = Date()

    init(_ decision: LeftoverDecision) {
        self.weekStart = decision.weekStart
        self.weekEnd = decision.weekEnd
        self.amountHalalas = decision.amount.halalas
        self.choiceRaw = decision.choice.rawValue
        self.decidedAt = decision.decidedAt
    }

    var decision: LeftoverDecision {
        LeftoverDecision(
            weekStart: weekStart,
            weekEnd: weekEnd,
            amount: Money(halalas: amountHalalas),
            choice: LeftoverChoice(rawValue: choiceRaw) ?? .savings,
            decidedAt: decidedAt
        )
    }
}
