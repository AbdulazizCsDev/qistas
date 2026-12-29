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

/// The monthly plan: what is taken from the salary before spending.
public struct BudgetPlan: Equatable, Sendable {
    public var salary: Money
    public var savingsTarget: Money
    /// Set aside from the salary for surprises.
    public var surprises: Money
    public var obligations: [PlannedObligation]

    public init(salary: Money, savingsTarget: Money, surprises: Money = .zero, obligations: [PlannedObligation]) {
        self.salary = salary
        self.savingsTarget = savingsTarget
        self.surprises = surprises
        self.obligations = obligations
    }

    public var plannedObligations: Money { obligations.map(\.monthlyAmount).sum() }

    /// What is left to spend in a normal month if everything goes to plan.
    public var plannedSpending: Money { salary - plannedObligations - savingsTarget - surprises }

    /// About how much that is for a normal week.
    public var plannedWeek: Money { plannedSpending * 7 / 30 }
}

public enum AffordVerdict: Equatable, Sendable {
    /// Fits in this week.
    case buyNow
    /// Fits in this week, but leaves little for the rest of it.
    case buyNowTight
    /// More than this week has, but the weeks until the salary can carry it.
    case buyNowFromLaterWeeks(weekBefore: Money, weekAfter: Money)
    case waitNextCycle
    case waitCycles(Int)
    case makeItAGoal
}

public struct AffordabilityResult: Equatable, Sendable {
    public var verdict: AffordVerdict
    /// Left of this week after buying now (negative when it is more than the week has).
    public var weekAfter: Money
    /// Left until the salary after buying now (negative when it does not fit).
    public var monthAfter: Money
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
    /// "أقدر أشتريه؟" — answered from the same numbers the home screen shows: this week
    /// first, then the weeks until the salary, then the salaries after it.
    public static func canAfford(
        price: Money,
        weeks: WeekPlan,
        plan: BudgetPlan,
        installments: Int? = nil
    ) -> AffordabilityResult {
        let week = weeks.current?.left ?? .zero
        let month = weeks.leftUntilSalary
        let perCycle = max(plan.plannedSpending, .zero)
        let verdict: AffordVerdict

        if price <= min(week, month) {
            let isLastDay = weeks.daysLeftInWeek <= 1
            let quarter = (weeks.current?.allowance ?? .zero) / 4
            verdict = !isLastDay && week - price < quarter ? .buyNowTight : .buyNow
        } else if price <= month {
            // What is left of this week goes first, and the rest comes out of the others.
            let days = max(weeks.daysAfterThisWeek, 1)
            let before = weeks.leftAfterThisWeek
            verdict = .buyNowFromLaterWeeks(weekBefore: before * 7 / days, weekAfter: (month - price) * 7 / days)
        } else if perCycle == .zero {
            verdict = .makeItAGoal
        } else {
            let shortfall = price - max(month, .zero)
            let cycles = (shortfall.halalas + perCycle.halalas - 1) / perCycle.halalas
            switch cycles {
            case ...1: verdict = .waitNextCycle
            case 2...3: verdict = .waitCycles(cycles)
            default: verdict = .makeItAGoal
            }
        }

        var result = AffordabilityResult(verdict: verdict, weekAfter: week - price, monthAfter: month - price)
        if let parts = installments, parts > 1 {
            let monthly = price.dividedRoundingUp(by: parts)
            result.installmentMonthly = monthly
            result.installmentFits = monthly <= perCycle && monthly <= max(month, .zero)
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
