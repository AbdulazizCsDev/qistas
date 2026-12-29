import Foundation

/// Where the money for a payment comes from, when it should not come out of its own week.
public enum CoverSource: String, CaseIterable, Sendable {
    /// Left on its week. That is what happens to every payment nobody chose about.
    case week
    case laterWeeks
    case savings
}

/// A payment, or a part of one, that its week does not carry.
public struct Cover: Equatable, Sendable {
    public var date: Date
    public var amount: Money
    public var source: CoverSource

    public init(date: Date, amount: Money, source: CoverSource) {
        self.date = date
        self.amount = amount
        self.source = source
    }
}

/// Money set aside from every salary for what nobody plans. What is left of it stays for the
/// months after.
public struct SurpriseFund: Equatable, Sendable {
    /// An amount the person set. It begins with the first salary after the month it was set in,
    /// so setting it never changes the numbers of the month they are living.
    public struct Setting: Equatable, Sendable {
        /// The first day of that month.
        public var monthStart: Date
        public var amount: Money

        public init(monthStart: Date, amount: Money) {
            self.monthStart = monthStart
            self.amount = amount
        }

        /// A salary message can move the beginning of a month by days. Two beginnings this
        /// close are the same month.
        static let sameMonth: TimeInterval = 14 * 24 * 3600

        func begins(before cycle: PayCycle) -> Bool { monthStart.addingTimeInterval(Self.sameMonth) < cycle.start }
        public func isSet(in cycle: PayCycle) -> Bool { abs(monthStart.timeIntervalSince(cycle.start)) < Self.sameMonth }
    }

    /// Set aside from this month's salary.
    public private(set) var fromThisSalary: Money
    /// Left from the months before.
    public private(set) var carried: Money
    public private(set) var usedThisMonth: Money
    /// What the next salary sets aside.
    public private(set) var next: Money

    public var balance: Money { max(carried + fromThisSalary - usedThisMonth, .zero) }
    /// It holds money, or held some this month.
    public var isOpen: Bool { fromThisSalary > .zero || carried > .zero }

    /// - Parameter used: Every payment that ever took from it.
    public init(settings: [Setting], used: [DatedMoney], salaries: SalaryCalendar, cycle: PayCycle) {
        let settings = settings.sorted { $0.monthStart < $1.monthStart }
        func amount(for cycle: PayCycle) -> Money { settings.last { $0.begins(before: cycle) }?.amount ?? .zero }

        fromThisSalary = amount(for: cycle)
        next = settings.last { $0.monthStart < cycle.end }?.amount ?? .zero
        usedThisMonth = used.filter { cycle.contains($0.date) }.map(\.amount).sum()
        carried = .zero
        guard let first = settings.first else { return }
        var month = salaries.cycle(containing: first.monthStart)
        // Months only move forward. The limit is there so a broken date can never hang the app.
        for _ in 0..<600 where month.start < cycle.start && !month.contains(cycle.start) {
            carried += amount(for: month) - used.filter { month.contains($0.date) }.map(\.amount).sum()
            carried = max(carried, .zero)
            month = salaries.cycle(containing: month.end)
        }
    }
}

extension WeekPicture {
    /// A payment worth asking about: more than a day and a half of an ordinary day this week,
    /// and never a small one.
    public func isBig(_ amount: Money) -> Bool {
        amount >= Money(riyals: 100) && amount * 2 * max(days.count, 1) >= max(allowance, .zero) * 3
    }
}

extension MonthInput {
    /// This month as it stood when a week began, to say what the week changed after it.
    public func without(spendingSince start: Date) -> MonthInput {
        var copy = self
        copy.spending.removeAll { $0.date >= start }
        copy.covers.removeAll { $0.date >= start }
        return copy
    }
}
