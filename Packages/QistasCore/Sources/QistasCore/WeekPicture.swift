import Foundation

extension Money {
    /// Rounds amounts to whole riyals so that they still add up to their rounded total.
    /// Rounding each one alone can leave a screen whose parts miss the total by a riyal.
    public static func whole(_ parts: [Money]) -> [Money] {
        let floors = parts.map { Int((Double($0.halalas) / 100).rounded(.down)) }
        var missing = parts.sum().roundedToRiyal.halalas / 100 - floors.reduce(0, +)
        var result = floors
        let byFraction = parts.indices.sorted {
            let (a, b) = (parts[$0].halalas - floors[$0] * 100, parts[$1].halalas - floors[$1] * 100)
            return a == b ? $0 < $1 : a > b
        }
        for index in byFraction where missing > 0 {
            result[index] += 1
            missing -= 1
        }
        return result.map { Money(riyals: $0) }
    }
}

/// This week day by day, in whole riyals that add up:
///
///     allowance = spent + left
///     spent = every day's spent
///     left = the room of today and of every day after it (when there is something left)
public struct WeekPicture: Equatable, Sendable {
    public struct Day: Equatable, Identifiable, Sendable {
        public var start: Date
        public var spent: Money
        /// What can still go that day. nil for days that passed.
        public var room: Money?
        public var isToday: Bool

        public var id: Date { start }
    }

    public var allowance: Money
    public var spent: Money
    /// Negative when more was spent than the week had.
    public var left: Money
    public var days: [Day]

    public init?(_ plan: WeekPlan, month: MonthInput, now: Date, calendar: Calendar = .riyadh) {
        guard let week = plan.current else { return nil }
        allowance = week.allowance.roundedToRiyal
        spent = week.spent.roundedToRiyal
        left = allowance - spent

        var starts: [Date] = []
        var day = week.start
        while day < week.end {
            starts.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        let today = calendar.startOfDay(for: max(now, week.start))
        let spending = Money.whole(starts.map { start in
            month.spent(from: start, to: calendar.date(byAdding: .day, value: 1, to: start)!)
        })

        let room = max(left, .zero)
        let after = starts.filter { $0 > today }.count
        let forToday = after == 0 ? room : min(max(plan.leftToday.roundedToRiyal, .zero), room)
        let (each, extra) = after == 0 ? (0, 0) : ((room - forToday).halalas / 100).quotientAndRemainder(dividingBy: after)
        days = starts.enumerated().map { index, start in
            let place = starts.count - index
            let amount: Money? = start < today ? nil : start == today ? forToday : Money(riyals: each + (place <= extra ? 1 : 0))
            return Day(start: start, spent: spending[index], room: amount, isToday: start == today)
        }
    }

    public var roomToday: Money { days.first(where: \.isToday)?.room ?? .zero }
}

/// Where this week's money came from, in whole riyals that add up:
///
///     salary + extra + carried = obligations + savings + surprises + covered
///                              + spent before + waiting + this week + later weeks
public struct MonthPicture: Equatable, Sendable {
    public var salary: Money
    /// Other money that arrived this month.
    public var extra: Money
    /// Left from last month's final week and moved here.
    public var carried: Money
    public var obligations: Money
    /// The monthly saving, less what it paid for, and what was left of finished weeks and
    /// sent there.
    public var savings: Money
    /// Set aside from this salary for surprises, spent or not.
    public var surprises: Money
    /// Payments the person took off their week, onto later weeks or savings.
    public var covered: Money
    public var spentBefore: Money
    /// Left of finished weeks, with no answer yet about where it goes.
    public var waiting: Money
    /// Negative when the month is already spent over.
    public var later: Money
    public var week: WeekPicture

    public init?(_ plan: WeekPlan, month: MonthInput, now: Date, calendar: Calendar = .riyadh) {
        guard let index = plan.currentIndex, let week = WeekPicture(plan, month: month, now: now, calendar: calendar) else { return nil }
        self.week = week
        var toSavings = Money.zero, toNextWeek = Money.zero, waiting = Money.zero
        for week in plan.weeks {
            switch week.state {
            case .decided(let amount, .savings): toSavings += amount
            case .decided(let amount, .nextWeek): toNextWeek += amount
            case .waiting(let amount): waiting += amount
            case .upcoming, .current, .spread: break
            }
        }
        self.waiting = waiting.roundedToRiyal
        salary = month.plan.salary.roundedToRiyal
        extra = month.extraIncome.map(\.amount).sum().roundedToRiyal
        carried = (plan.weeks.map(\.movedIn).sum() - toNextWeek).roundedToRiyal
        obligations = month.board.committed.roundedToRiyal
        savings = (max(month.plan.savingsTarget - month.covered(by: .savings), .zero) + toSavings).roundedToRiyal
        surprises = month.plan.surprises.roundedToRiyal
        covered = (month.covered(by: .savings) + month.covered(by: .laterWeeks)).roundedToRiyal
        spentBefore = plan.weeks[..<index].map(\.spent).sum().roundedToRiyal
        // The largest and least exact part takes the riyal or two that rounding moves.
        later = salary + extra + carried - obligations - savings - surprises - covered - spentBefore - self.waiting - week.spent - max(week.left, .zero)
    }

    public var income: Money { salary + extra + carried }
}
