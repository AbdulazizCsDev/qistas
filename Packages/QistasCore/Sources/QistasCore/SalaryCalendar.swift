import Foundation

public struct SalaryPayment: Hashable, Sendable {
    public var date: Date
    public var amount: Money

    public init(date: Date, amount: Money) {
        self.date = date
        self.amount = amount
    }
}

/// Months that begin when the salary really arrives.
///
/// Every month has an expected payday. When a salary message came close to it, the month
/// begins on that message's day instead; with no message it begins on the expected day.
/// Each payday has exactly one beginning, so months never overlap and no day is left out,
/// whatever the expected day is set to.
public struct SalaryCalendar: Sendable {
    public let payday: Int
    let calendar: Calendar
    /// The salary of each expected payday that has one.
    private let salaries: [Date: SalaryPayment]

    /// How far from the expected day a salary can arrive. Holidays can bring it more than
    /// a week early. Anything further away is extra money, not the start of a month.
    static let reach = 10
    /// This close to payday, even a much smaller payment is the salary.
    static let surelySalary = 3

    public init(payday: Int, payments: [SalaryPayment], calendar: Calendar = .riyadh) {
        self.payday = payday
        self.calendar = calendar

        var candidates: [Date: [SalaryPayment]] = [:]
        for payment in payments {
            let day = calendar.startOfDay(for: payment.date)
            let nearest = (-1...1)
                .map { Self.expected(monthsFrom: day, $0, payday: payday, calendar: calendar) }
                .min { abs($0.timeIntervalSince(day)) < abs($1.timeIntervalSince(day)) }!
            if Self.days(from: day, to: nearest, calendar) <= Self.reach { candidates[nearest, default: []].append(payment) }
        }

        // Two payments worded as a salary around one payday: the one closest to last
        // month's salary is the salary, and the other is a bonus.
        var chosen: [Date: SalaryPayment] = [:]
        var usual: Money?
        for expected in candidates.keys.sorted() {
            let likely = candidates[expected]!.sorted { $0.date < $1.date }.filter {
                guard let usual else { return true }
                return $0.amount * 2 >= usual || Self.days(from: $0.date, to: expected, calendar) <= Self.surelySalary
            }
            let salary = usual.map { usual in
                likely.min { ($0.amount - usual).magnitude < ($1.amount - usual).magnitude }
            } ?? likely.min { $0.amount > $1.amount }
            if let salary {
                chosen[expected] = salary
                usual = salary.amount
            }
        }
        salaries = chosen
    }

    /// The month a date falls in, ending where the next one begins.
    public func cycle(containing date: Date) -> PayCycle {
        // An early or late salary moves a beginning by days, never by a whole month.
        let begins = (-2...2).map { begin(Self.expected(monthsFrom: date, $0, payday: payday, calendar: calendar)) }
        let index = begins.lastIndex { $0 <= date } ?? 0
        return PayCycle(start: begins[index], end: begins[min(index + 1, begins.count - 1)])
    }

    /// Whether this payment began a month. Other payments worded as a salary are extra income.
    public func isSalary(_ payment: SalaryPayment) -> Bool { salaries.values.contains(payment) }

    /// The month before this one.
    public func cycle(before cycle: PayCycle) -> PayCycle { self.cycle(containing: cycle.start.addingTimeInterval(-1)) }

    /// The salary that began a month, when its message is there.
    public func salary(of cycle: PayCycle) -> SalaryPayment? {
        salaries.values.first { calendar.startOfDay(for: $0.date) == cycle.start }
    }

    /// The most recent salary.
    public var latest: SalaryPayment? { salaries.values.max { $0.date < $1.date } }

    private func begin(_ expected: Date) -> Date {
        salaries[expected].map { calendar.startOfDay(for: $0.date) } ?? expected
    }

    /// The expected payday in the month `shift` months from a date. A payday past the end
    /// of a short month falls on that month's last day.
    private static func expected(monthsFrom date: Date, _ shift: Int, payday: Int, calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month], from: date)
        parts.day = 1
        let first = calendar.date(byAdding: .month, value: shift, to: calendar.date(from: parts)!)!
        let days = calendar.range(of: .day, in: .month, for: first)?.count ?? 28
        return calendar.date(byAdding: .day, value: min(max(payday, 1), days) - 1, to: first)!
    }

    private static func days(from a: Date, to b: Date, _ calendar: Calendar) -> Int {
        abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? .max)
    }
}
