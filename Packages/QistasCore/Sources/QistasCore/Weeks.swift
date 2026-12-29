import Foundation

/// Where money left at the end of a week goes.
public enum LeftoverChoice: String, CaseIterable, Sendable {
    case savings
    case nextWeek
}

/// The answer to "what about what was left of that week?". The amount is kept as it was
/// asked, so a message that arrives late never changes what the person agreed to.
public struct LeftoverDecision: Equatable, Sendable {
    public var weekStart: Date
    public var weekEnd: Date
    public var amount: Money
    public var choice: LeftoverChoice
    public var decidedAt: Date

    public init(weekStart: Date, weekEnd: Date, amount: Money, choice: LeftoverChoice, decidedAt: Date) {
        self.weekStart = weekStart
        self.weekEnd = weekEnd
        self.amount = amount
        self.choice = choice
        self.decidedAt = decidedAt
    }

    /// Whether this is the answer about a week.
    public func speaks(for week: BudgetWeek) -> Bool { middle >= week.start && middle < week.end }

    /// The middle of the week it was about. A salary that arrives early or late can move a
    /// week's edge by a few days, and the middle still falls in the same week.
    var middle: Date { weekStart.addingTimeInterval(weekEnd.timeIntervalSince(weekStart) / 2) }
}

/// Money in or out on a day.
public struct DatedMoney: Equatable, Sendable {
    public var date: Date
    public var amount: Money

    public init(date: Date, amount: Money) {
        self.date = date
        self.amount = amount
    }
}

/// Everything that decides one salary month.
public struct MonthInput: Sendable {
    public var cycle: PayCycle
    public var plan: BudgetPlan
    public var payments: [ObligationPayment]
    /// Everyday buying and wishes together. What others paid back is negative.
    public var spending: [DatedMoney]
    public var extraIncome: [DatedMoney]
    /// Payments that something else carries. They are not in `spending`.
    public var covers: [Cover]

    /// - Parameters:
    ///   - payments: Also the ones from earlier months, to know again what was chosen for them.
    ///   - covers: Payments, or parts of them, that are left out of `spending`.
    public init(
        cycle: PayCycle, plan: BudgetPlan, payments: [ObligationPayment] = [], spending: [DatedMoney] = [], extraIncome: [DatedMoney] = [], covers: [Cover] = []
    ) {
        self.cycle = cycle
        self.plan = plan
        let earlier = payments.filter { $0.date < cycle.start }
        self.payments = payments.filter { cycle.contains($0.date) }.map { payment in
            guard (payment.obligationID ?? "").isEmpty else { return payment }
            var known = payment
            known.obligationID = ObligationBoard.remembered(payment, from: earlier)
            return known
        }
        // No week comes after the last one, so it carries its own payments. A salary that
        // arrives early can make a week the last one after the choice.
        let last = WeekPlan.split(cycle, calendar: .riyadh).last?.start ?? cycle.end
        func staysOnWeek(_ cover: Cover) -> Bool { cover.source == .week || (cover.source == .laterWeeks && cover.date >= last) }
        let inMonth = covers.filter { cycle.contains($0.date) }
        self.covers = inMonth.filter { !staysOnWeek($0) }
        self.spending = spending.filter { cycle.contains($0.date) }
            + inMonth.filter(staysOnWeek).map { DatedMoney(date: $0.date, amount: $0.amount) }
        self.extraIncome = extraIncome.filter { cycle.contains($0.date) }
        // What was said about an obligation last month says nothing about this one.
        for index in self.plan.obligations.indices {
            if let mark = self.plan.obligations[index].mark, !cycle.contains(mark.date) { self.plan.obligations[index].mark = nil }
        }
    }

    public var board: ObligationBoard { board(before: cycle.end) }

    /// Obligations as they were known before a moment, so something paid in the third week
    /// does not change what the first week was allowed.
    func board(before limit: Date) -> ObligationBoard {
        var obligations = plan.obligations
        for index in obligations.indices {
            if let mark = obligations[index].mark, mark.date >= limit { obligations[index].mark = nil }
        }
        return ObligationBoard(obligations: obligations, payments: payments.filter { $0.date < limit })
    }

    /// What the month leaves for spending, as known before a moment.
    func pool(before limit: Date) -> Money {
        plan.salary + extraIncome.filter { $0.date < limit }.map(\.amount).sum()
            - board(before: limit).committed - plan.surprises
            // What savings pay for never reaches a week. More than was planned to be saved
            // has to come from somewhere, so the weeks carry the rest.
            - max(plan.savingsTarget, covered(by: .savings))
    }

    public func covered(by source: CoverSource, from start: Date = .distantPast, to end: Date = .distantFuture) -> Money {
        covers.filter { $0.source == source && $0.date >= start && $0.date < end }.map(\.amount).sum()
    }

    func spent(from start: Date, to end: Date) -> Money {
        spending.filter { $0.date >= start && $0.date < end }.map(\.amount).sum()
    }
}

public struct BudgetWeek: Equatable, Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        case upcoming
        case current
        /// Finished with money left, and nobody said yet where it goes. It is kept apart,
        /// in no other week, until they do.
        case waiting(Money)
        case decided(Money, LeftoverChoice)
        /// Finished, and the difference went to the weeks after it: money left (positive)
        /// or spent over (negative).
        case spread(Money)
    }

    public var start: Date
    /// Not included: the first moment of the next week.
    public var end: Date
    /// What this week can take, including what was moved to it.
    public var allowance: Money
    /// The part of the allowance that was moved here from an earlier week.
    public var movedIn: Money
    public var spent: Money
    /// Payments of this week that the ones after it carry. Not in `spent`.
    public var passedOn: Money = .zero
    public var state: State

    public var id: Date { start }
    public var left: Money { allowance - spent }
}

/// A salary month cut into weeks, with one number for each.
///
/// Weeks run from Sunday to Saturday inside the salary month. One or two days at either edge
/// join the week beside them. The money that is not set aside is shared by the number of days,
/// again at the start of every week, so spending over the week lowers the ones after it a
/// little each and nothing is ever counted twice:
///
///     the month's money = spent + passed on + this week's left + later weeks + waiting + decided
public struct WeekPlan: Equatable, Sendable {
    public var weeks: [BudgetWeek]
    public var currentIndex: Int?
    /// This week and the ones after it, until the salary.
    public var leftUntilSalary: Money
    /// Days of this week from today on, counting today.
    public var daysLeftInWeek: Int
    /// What can still go today so the rest of the week gets the same each day.
    public var leftToday: Money

    public var current: BudgetWeek? { currentIndex.map { weeks[$0] } }
    public var waiting: [BudgetWeek] {
        weeks.filter { if case .waiting = $0.state { return true } else { return false } }
    }

    /// Money and days after this week. A week that went over already took from the rest.
    public var leftAfterThisWeek: Money { leftUntilSalary - max(current?.left ?? .zero, .zero) }
    var daysAfterThisWeek: Int

    /// - Parameters:
    ///   - decisions: Every answer so far.
    ///   - moved: What those answers add to later weeks (see `moved`). It can come from the
    ///     month before: money left at its end goes to the first week of this one.
    ///   - askingSince: Weeks that ended before this are never asked about. Their difference
    ///     goes to the weeks after them.
    public init(_ month: MonthInput, decisions: [LeftoverDecision], moved: [DatedMoney], askingSince: Date, now: Date, calendar: Calendar = .riyadh) {
        let spans = Self.split(month.cycle, calendar: calendar)
        weeks = []
        currentIndex = nil
        leftUntilSalary = .zero
        daysLeftInWeek = 0
        leftToday = .zero
        daysAfterThisWeek = 0

        func days(_ from: Date, _ to: Date) -> Int { calendar.dateComponents([.day], from: from, to: to).day ?? 0 }

        // Money that already has a place: spent, passed on, decided, or waiting for an answer.
        var placed = Money.zero
        var movedSoFar = Money.zero
        // Set once this week is reached: what the weeks after it have to share.
        var later: Money?

        for (index, span) in spans.enumerated() {
            let daysToEnd = days(span.start, month.cycle.end)
            func share(of money: Money) -> Money {
                guard index < spans.count - 1 else { return money }
                // Whole riyals, so the number on the screen is the real one.
                return Money(riyals: money.halalas * days(span.start, span.end) / daysToEnd / 100)
            }

            if let later {
                // Earlier upcoming weeks were already taken out of what is shared.
                let taken = weeks.filter { $0.state == .upcoming }.map(\.allowance).sum()
                weeks.append(BudgetWeek(start: span.start, end: span.end, allowance: share(of: later - taken), movedIn: .zero, spent: .zero, state: .upcoming))
                continue
            }

            let movedIn = moved.filter { $0.date >= span.start && $0.date < span.end }.map(\.amount).sum()
            let free = month.pool(before: span.end) + movedSoFar - placed
            movedSoFar += movedIn
            let spent = month.spent(from: span.start, to: span.end)
            let passedOn = month.covered(by: .laterWeeks, from: span.start, to: span.end)
            var week = BudgetWeek(
                start: span.start, end: span.end, allowance: share(of: free) + movedIn, movedIn: movedIn, spent: spent, passedOn: passedOn, state: .current
            )
            // Gone from the month, but this week's own number does not feel it.
            placed += spent + passedOn

            if span.end > now {
                currentIndex = index
                leftUntilSalary = month.pool(before: month.cycle.end) + movedSoFar - placed
                later = leftUntilSalary - max(week.left, .zero)
                daysAfterThisWeek = days(span.end, month.cycle.end)
                let today = calendar.startOfDay(for: max(now, span.start))
                daysLeftInWeek = max(1, days(today, span.end))
                let spentToday = month.spent(from: today, to: span.end)
                leftToday = min(week.left, Money(riyals: (week.left + spentToday).halalas / daysLeftInWeek / 100) - spentToday)
            } else {
                let answers = decisions.filter { $0.speaks(for: week) }
                let whole = Money(riyals: week.left.halalas / 100)
                if let answer = answers.first {
                    let amount = answers.map(\.amount).sum()
                    week.state = .decided(amount, answer.choice)
                    placed += amount
                } else if whole > .zero, span.end > askingSince {
                    week.state = .waiting(whole)
                    placed += whole
                } else {
                    week.state = .spread(week.left)
                }
            }
            weeks.append(week)
        }
    }

    /// Money that goes to a later week, dated the day it gets there: the day of the answer, or
    /// the end of its own week when a late salary made that week longer after the answer.
    public static func moved(_ decisions: [LeftoverDecision], salaries: SalaryCalendar, calendar: Calendar = .riyadh) -> [DatedMoney] {
        decisions.filter { $0.choice == .nextWeek }.map { decision in
            let week = split(salaries.cycle(containing: decision.middle), calendar: calendar)
                .first { $0.contains(decision.middle) }
            return DatedMoney(date: max(decision.decidedAt, week?.end ?? decision.weekEnd), amount: decision.amount)
        }
    }

    static func split(_ cycle: PayCycle, calendar: Calendar) -> [PayCycle] {
        var spans: [PayCycle] = []
        var start = cycle.start
        while start < cycle.end {
            let toSunday = 8 - calendar.component(.weekday, from: start)
            let end = min(calendar.date(byAdding: .day, value: toSunday, to: start)!, cycle.end)
            spans.append(PayCycle(start: start, end: end))
            start = end
        }
        func isShort(_ span: PayCycle) -> Bool {
            (calendar.dateComponents([.day], from: span.start, to: span.end).day ?? 0) < 3
        }
        if spans.count > 1, isShort(spans[0]) {
            spans[1] = PayCycle(start: spans[0].start, end: spans[1].end)
            spans.removeFirst()
        }
        if spans.count > 1, let last = spans.last, isShort(last) {
            spans.removeLast()
            spans[spans.count - 1] = PayCycle(start: spans[spans.count - 1].start, end: last.end)
        }
        return spans
    }
}
