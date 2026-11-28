import Foundation

/// One salary period: from payday up to (not including) the next payday.
public struct PayCycle: Equatable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// The cycle that contains `date`, for a salary paid on day `payday` of each month.
    /// A payday past the end of a short month falls on that month's last day.
    public static func containing(_ date: Date, payday: Int, calendar: Calendar = .riyadh) -> PayCycle {
        func payDate(inMonthOf reference: Date) -> Date {
            var parts = calendar.dateComponents([.year, .month], from: reference)
            parts.day = 1
            let firstOfMonth = calendar.date(from: parts)!
            let days = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 28
            parts.day = min(max(payday, 1), days)
            return calendar.date(from: parts)!
        }
        func shift(_ reference: Date, months: Int) -> Date {
            calendar.date(byAdding: .month, value: months, to: reference)!
        }
        var parts = calendar.dateComponents([.year, .month], from: date)
        parts.day = 1
        let firstOfMonth = calendar.date(from: parts)!

        let thisMonth = payDate(inMonthOf: firstOfMonth)
        if date >= thisMonth {
            return PayCycle(start: thisMonth, end: payDate(inMonthOf: shift(firstOfMonth, months: 1)))
        }
        return PayCycle(start: payDate(inMonthOf: shift(firstOfMonth, months: -1)), end: thisMonth)
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    /// Days left until the next salary, counting today. Never less than 1.
    public func daysRemaining(from date: Date, calendar: Calendar = .riyadh) -> Int {
        let from = calendar.startOfDay(for: date)
        let to = calendar.startOfDay(for: end)
        return max(1, calendar.dateComponents([.day], from: from, to: to).day ?? 1)
    }
}

public struct PlannedObligation: Equatable, Sendable {
    public var name: String
    /// Spending in this category counts toward this obligation (e.g. "بنزين").
    public var category: String
    /// What this obligation costs per month (a lump sum is spread over the months it covers).
    public var monthlyAmount: Money

    public init(name: String, category: String, monthlyAmount: Money) {
        self.name = name
        self.category = category
        self.monthlyAmount = monthlyAmount
    }
}

/// The monthly plan: where the salary is meant to go.
public struct BudgetPlan: Equatable, Sendable {
    public var salary: Money
    public var dailyBudget: Money
    public var savingsTarget: Money
    public var obligations: [PlannedObligation]

    public init(salary: Money, dailyBudget: Money, savingsTarget: Money, obligations: [PlannedObligation]) {
        self.salary = salary
        self.dailyBudget = dailyBudget
        self.savingsTarget = savingsTarget
        self.obligations = obligations
    }

    public var plannedObligations: Money { obligations.map(\.monthlyAmount).sum() }

    /// What is left for wishes in a normal month if everything goes to plan.
    public var plannedWishBudget: Money {
        salary - plannedObligations - savingsTarget - dailyBudget
    }
}

/// What actually happened in the current cycle.
public struct CycleActivity: Equatable, Sendable {
    public var obligationPaidByCategory: [String: Money]
    public var dailySpent: Money
    public var wishSpent: Money
    public var extraIncome: Money

    public init(
        obligationPaidByCategory: [String: Money] = [:],
        dailySpent: Money = .zero,
        wishSpent: Money = .zero,
        extraIncome: Money = .zero
    ) {
        self.obligationPaidByCategory = obligationPaidByCategory
        self.dailySpent = dailySpent
        self.wishSpent = wishSpent
        self.extraIncome = extraIncome
    }
}

public struct BudgetSnapshot: Equatable, Sendable {
    /// The headline number: what can go to wishes this cycle without touching anything else.
    public var availableForWishes: Money
    /// Obligations as they really are: the plan, or more if a category went over.
    public var committed: Money
    public var obligationsPaid: Money
    public var dailyRemaining: Money
    /// What can be spent today and still keep the daily budget until payday.
    public var todayAllowance: Money
    public var daysRemaining: Int
    public var dailyOverspend: Money
}

public enum AffordVerdict: Equatable, Sendable {
    case buyNow
    case buyNowTight
    case waitNextCycle
    case waitCycles(Int)
    case makeItAGoal
}

public struct AffordabilityResult: Equatable, Sendable {
    public var verdict: AffordVerdict
    /// Wishes money left after buying now (negative when it does not fit).
    public var remainingAfter: Money
    public var installmentMonthly: Money?
    public var installmentFits: Bool?
}

public struct SavingsGoal: Equatable, Sendable {
    public var id: String
    public var name: String
    public var target: Money
    public var saved: Money
    /// 1 is the most important.
    public var priority: Int

    public init(id: String, name: String, target: Money, saved: Money, priority: Int) {
        self.id = id
        self.name = name
        self.target = target
        self.saved = saved
        self.priority = priority
    }
}

public struct GoalProjection: Equatable, Sendable {
    public var id: String
    /// Months from now until this goal is fully saved, filling goals in priority order.
    /// nil when there is no monthly saving to reach it.
    public var monthsFromNow: Int?
}

public enum BudgetEngine {
    public static func snapshot(
        plan: BudgetPlan,
        activity: CycleActivity,
        cycle: PayCycle,
        today: Date,
        calendar: Calendar = .riyadh
    ) -> BudgetSnapshot {
        var plannedByCategory: [String: Money] = [:]
        for obligation in plan.obligations {
            plannedByCategory[obligation.category, default: .zero] += obligation.monthlyAmount
        }
        let categories = Set(plannedByCategory.keys).union(activity.obligationPaidByCategory.keys)
        var committed = Money.zero
        for category in categories {
            committed += max(plannedByCategory[category] ?? .zero, activity.obligationPaidByCategory[category] ?? .zero)
        }
        let obligationsPaid = activity.obligationPaidByCategory.values.sum()

        let dailyUsed = max(plan.dailyBudget, activity.dailySpent)
        let available = plan.salary + activity.extraIncome - committed - plan.savingsTarget - dailyUsed - activity.wishSpent

        let days = cycle.daysRemaining(from: today, calendar: calendar)
        let dailyRemaining = max(.zero, plan.dailyBudget - activity.dailySpent)
        return BudgetSnapshot(
            availableForWishes: available,
            committed: committed,
            obligationsPaid: obligationsPaid,
            dailyRemaining: dailyRemaining,
            todayAllowance: dailyRemaining / days,
            daysRemaining: days,
            dailyOverspend: max(.zero, activity.dailySpent - plan.dailyBudget)
        )
    }

    /// "أقدر أشتريه؟" — whether a price fits now, and if not, how long until it does.
    public static func canAfford(
        price: Money,
        snapshot: BudgetSnapshot,
        plan: BudgetPlan,
        installments: Int? = nil
    ) -> AffordabilityResult {
        let available = snapshot.availableForWishes
        let perCycle = max(plan.plannedWishBudget, .zero)
        let verdict: AffordVerdict

        if price <= available {
            let left = available - price
            verdict = left < perCycle / 10 ? .buyNowTight : .buyNow
        } else if perCycle == .zero {
            verdict = .makeItAGoal
        } else {
            let shortfall = price - max(available, .zero)
            let cycles = (shortfall.halalas + perCycle.halalas - 1) / perCycle.halalas
            switch cycles {
            case ...1: verdict = .waitNextCycle
            case 2...3: verdict = .waitCycles(cycles)
            default: verdict = .makeItAGoal
            }
        }

        var result = AffordabilityResult(verdict: verdict, remainingAfter: available - price)
        if let parts = installments, parts > 1 {
            let monthly = price.dividedRoundingUp(by: parts)
            result.installmentMonthly = monthly
            result.installmentFits = monthly <= perCycle && monthly <= max(available, .zero)
        }
        return result
    }

    /// Fills goals one after another in priority order with the monthly saving.
    public static func project(goals: [SavingsGoal], monthlySavings: Money) -> [GoalProjection] {
        let ordered = goals.sorted { ($0.priority, $0.name) < ($1.priority, $1.name) }
        var months = 0
        var projections: [GoalProjection] = []
        for goal in ordered {
            let remaining = max(.zero, goal.target - goal.saved)
            if remaining == .zero {
                projections.append(GoalProjection(id: goal.id, monthsFromNow: 0))
                continue
            }
            guard monthlySavings > .zero else {
                projections.append(GoalProjection(id: goal.id, monthsFromNow: nil))
                continue
            }
            months += (remaining.halalas + monthlySavings.halalas - 1) / monthlySavings.halalas
            projections.append(GoalProjection(id: goal.id, monthsFromNow: months))
        }
        return projections
    }
}
