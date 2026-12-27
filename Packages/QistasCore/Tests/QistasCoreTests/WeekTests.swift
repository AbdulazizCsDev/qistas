import XCTest
@testable import QistasCore

/// Sample figures only. 27 Dec 2026 is a Sunday.
final class WeekTests: XCTestCase {
    private let calendar = Calendar.riyadh
    private func sar(_ riyals: Int) -> Money { Money(riyals: riyals) }
    private func date(_ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: m == 12 ? 2026 : 2027, month: m, day: d, hour: h))!
    }

    /// 3 days, then 7, 7, 7, and 8 with the odd last day.
    private var cycle: PayCycle { PayCycle(start: date(12, 24), end: date(1, 25)) }
    private let salaries = SalaryCalendar(payday: 25, payments: [])

    private func month(
        pool: Int = 3200, spending: [DatedMoney] = [], payments: [ObligationPayment] = [], income: [DatedMoney] = [], cycle: PayCycle? = nil
    ) -> MonthInput {
        let plan = BudgetPlan(
            salary: sar(pool + 2000), savingsTarget: sar(1000),
            obligations: [PlannedObligation(name: "إيجار", category: "إيجار", monthlyAmount: sar(1000))]
        )
        return MonthInput(cycle: cycle ?? self.cycle, plan: plan, payments: payments, spending: spending, extraIncome: income)
    }

    private func plan(_ month: MonthInput, _ decisions: [LeftoverDecision] = [], since: Date? = nil, now: Date) -> WeekPlan {
        let calendar = SalaryCalendar(payday: 25, payments: [SalaryPayment(date: month.cycle.start, amount: month.plan.salary)])
        return WeekPlan(month, decisions: decisions, moved: WeekPlan.moved(decisions, salaries: calendar), askingSince: since ?? date(12, 24), now: now)
    }

    private func bought(_ riyals: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> DatedMoney { DatedMoney(date: date(m, d, h), amount: sar(riyals)) }

    private func decide(_ week: BudgetWeek, _ choice: LeftoverChoice, at: Date) -> LeftoverDecision {
        guard case .waiting(let amount) = week.state else { XCTFail("nothing to decide"); return LeftoverDecision(weekStart: at, weekEnd: at, amount: .zero, choice: choice, decidedAt: at) }
        return LeftoverDecision(weekStart: week.start, weekEnd: week.end, amount: amount, choice: choice, decidedAt: at)
    }

    func testWeeksRunSundayToSaturdayAndShortEdgesJoinTheirNeighbour() {
        XCTAssertEqual(WeekPlan.split(cycle, calendar: calendar).map(\.start), [date(12, 24), date(12, 27), date(1, 3), date(1, 10), date(1, 17)])
        XCTAssertEqual(WeekPlan.split(cycle, calendar: calendar).last?.end, date(1, 25))
        // Begins on a Friday: Friday and Saturday join the week after.
        let friday = PayCycle(start: date(12, 25), end: date(1, 24))
        XCTAssertEqual(WeekPlan.split(friday, calendar: calendar).map(\.start), [date(12, 25), date(1, 3), date(1, 10), date(1, 17)])
        // Every start and length: no gap, no overlap, never under 3 days.
        for offset in 0..<31 {
            for length in 18...45 {
                let start = calendar.date(byAdding: .day, value: offset, to: date(12, 1))!
                let spans = WeekPlan.split(PayCycle(start: start, end: calendar.date(byAdding: .day, value: length, to: start)!), calendar: calendar)
                XCTAssertEqual(spans.first?.start, start)
                for (a, b) in zip(spans, spans.dropFirst()) { XCTAssertEqual(a.end, b.start) }
                for span in spans { XCTAssertTrue((3...9).contains(calendar.dateComponents([.day], from: span.start, to: span.end).day!)) }
            }
        }
    }

    func testSharesByDaysAndFallsWithEachPurchase() {
        let start = plan(month(), now: date(12, 24, 9))
        XCTAssertEqual(start.weeks.map(\.allowance), [300, 700, 700, 700, 800].map(sar))
        XCTAssertEqual(start.leftToday, sar(100))
        XCTAssertEqual(start.leftUntilSalary, sar(3200))

        let after = plan(month(spending: [bought(40, 12, 24), bought(30, 12, 24, 13)]), now: date(12, 24, 14))
        XCTAssertEqual(after.current?.left, sar(230))
        XCTAssertEqual(after.leftToday, sar(30))
        XCTAssertEqual(after.weeks[1].allowance, sar(700), "spending inside the week leaves the others alone")
        // The next day shares what is left.
        XCTAssertEqual(plan(month(spending: [bought(70, 12, 24)]), now: date(12, 25, 9)).leftToday, sar(115))
    }

    func testPayingAnObligationInAnyWeekChangesNoWeek() {
        let payment = ObligationPayment(id: 1, date: date(12, 30, 9), amount: sar(1000), category: "إيجار")
        XCTAssertEqual(plan(month(payments: [payment]), now: date(12, 30, 10)).weeks.map(\.allowance), plan(month(), now: date(12, 30, 10)).weeks.map(\.allowance))
    }

    func testLeftoverToSavingsOrNextWeekMovesExactlyThatMuch() {
        let spending = month(spending: [bought(215, 12, 25)])
        let now = date(12, 27, 9)
        let asked = plan(spending, now: now)
        XCTAssertEqual(asked.waiting.map(\.state), [.waiting(sar(85))])
        XCTAssertEqual(asked.current?.allowance, sar(700), "the waiting money is in no week yet")
        XCTAssertEqual(asked.leftUntilSalary, sar(2900))

        let saved = plan(spending, [decide(asked.weeks[0], .savings, at: now)], now: now)
        XCTAssertEqual(saved.waiting, [])
        XCTAssertEqual(saved.weeks.dropFirst().map(\.allowance), asked.weeks.dropFirst().map(\.allowance))
        XCTAssertEqual(saved.leftUntilSalary, sar(2900))

        let moved = plan(spending, [decide(asked.weeks[0], .nextWeek, at: now)], now: now)
        XCTAssertEqual(moved.waiting, [])
        XCTAssertEqual(moved.weeks.dropFirst().map(\.allowance), [785, 700, 700, 800].map(sar))
        XCTAssertEqual(moved.leftUntilSalary, sar(2985))
    }

    func testOverspendingIsSharedByTheWeeksAfterWithoutAsking() {
        let over = plan(month(spending: [bought(590, 12, 25)]), now: date(12, 27, 9))
        XCTAssertEqual(over.waiting, [])
        XCTAssertEqual(over.weeks[0].state, .spread(sar(-290)))
        // 2610 over 29 days is 90 a day.
        XCTAssertEqual(over.weeks.dropFirst().map(\.allowance), [630, 630, 630, 720].map(sar))
        // While the week is still running, the later weeks already show it.
        XCTAssertEqual(plan(month(spending: [bought(590, 12, 25)]), now: date(12, 25, 13)).weeks[1].allowance, sar(630))
    }

    func testUnansweredStaysApartAndAnsweringLateGoesToTheWeekOfTheAnswer() {
        let spending = month(spending: [bought(215, 12, 25), bought(700, 12, 29)])
        let now = date(1, 5)
        let asked = plan(spending, now: now)
        XCTAssertEqual(asked.waiting.count, 1)
        XCTAssertEqual(asked.leftUntilSalary, sar(3200 - 915 - 85))
        let answered = plan(spending, [decide(asked.weeks[0], .nextWeek, at: now)], now: now)
        XCTAssertEqual(answered.current?.allowance, asked.current!.allowance + sar(85))
        XCTAssertEqual(answered.current?.movedIn, sar(85))
    }

    /// A message dated in a closed week, or one filed again, after the question was answered.
    func testLateMessageChangesTheRemainingWeeksAndNotTheAnswer() {
        let now = date(12, 27, 9)
        let before = plan(month(spending: [bought(215, 12, 25)]), now: now)
        for choice in LeftoverChoice.allCases {
            let answer = decide(before.weeks[0], choice, at: now)
            let late = plan(month(spending: [bought(215, 12, 25), bought(290, 12, 26)]), [answer], now: now)
            XCTAssertEqual(late.weeks[0].state, .decided(sar(85), choice))
            XCTAssertEqual(late.waiting, [], "it does not ask again")
            XCTAssertEqual(late.leftUntilSalary, plan(month(spending: [bought(215, 12, 25)]), [answer], now: now).leftUntilSalary - sar(290))
            XCTAssertEqual(late.weeks[2].allowance, sar(630))
        }
    }

    func testExtraMoneyAndObligationsGoingOverDoNotRewriteFinishedWeeks() {
        let now = date(12, 28, 9)
        let extra = plan(month(spending: [bought(215, 12, 25)], income: [bought(290, 12, 28)]), now: now)
        XCTAssertEqual(extra.weeks[0].state, .waiting(sar(85)))
        XCTAssertEqual(extra.weeks[1].allowance, sar(770))
        let unplanned = ObligationPayment(id: 1, date: date(12, 28, 8), amount: sar(290), category: "رسوم")
        let over = plan(month(spending: [bought(215, 12, 25)], payments: [unplanned]), now: now)
        XCTAssertEqual(over.weeks[0].state, .waiting(sar(85)))
        XCTAssertEqual(over.weeks[1].allowance, sar(630))
    }

    func testWeeksBeforeTheUpdateAreNotAskedAbout() {
        let quiet = plan(month(spending: [bought(10, 12, 25)]), since: date(12, 28), now: date(12, 28, 9))
        XCTAssertEqual(quiet.waiting, [])
        XCTAssertEqual(quiet.weeks[0].state, .spread(sar(290)))
        XCTAssertEqual(quiet.weeks[1].allowance, sar(770))
    }

    func testLastWeekGoesToTheNextMonth() {
        let all = [bought(300, 12, 25), bought(700, 12, 28), bought(700, 1, 4), bought(700, 1, 11), bought(500, 1, 18)]
        let now = date(1, 25, 9)
        let old = plan(month(spending: all), now: now)
        XCTAssertNil(old.current)
        XCTAssertEqual(old.waiting.map(\.state), [.waiting(sar(300))])
        let answer = decide(old.waiting[0], .nextWeek, at: now)

        let next = PayCycle(start: date(1, 25), end: date(2, 25))
        let fresh = plan(month(cycle: next), now: now)
        let carried = plan(month(cycle: next), [answer], now: now)
        XCTAssertEqual(carried.leftUntilSalary, fresh.leftUntilSalary + sar(300))
        XCTAssertEqual(carried.current?.allowance, fresh.current!.allowance + sar(300))
        XCTAssertEqual(carried.weeks[1].allowance, fresh.weeks[1].allowance)
        XCTAssertEqual(plan(month(spending: all), [answer], now: now).waiting, [])
    }

    /// The month was thought to end on the 25th, he answered that morning, and then the
    /// salary came on the 26th or the 27th.
    func testLateSalaryAfterTheAnswerLosesNothing() {
        let all = [bought(300, 12, 25), bought(700, 12, 28), bought(700, 1, 4), bought(700, 1, 11), bought(500, 1, 18)]
        let answer = decide(plan(month(spending: all), now: date(1, 25, 9)).waiting[0], .nextWeek, at: date(1, 25, 9))
        for payday in [26, 27] {
            let late = SalaryCalendar(payday: 25, payments: [
                SalaryPayment(date: date(12, 24, 1), amount: sar(5200)), SalaryPayment(date: date(1, payday, 1), amount: sar(5200)),
            ])
            let moved = WeekPlan.moved([answer], salaries: late)
            let now = date(1, payday, 9)
            let old = WeekPlan(month(spending: all, cycle: late.cycle(containing: date(1, 20))), decisions: [answer], moved: moved, askingSince: date(12, 24), now: now)
            let new = WeekPlan(month(cycle: late.cycle(containing: now)), decisions: [answer], moved: moved, askingSince: date(12, 24), now: now)
            let waiting = old.waiting.map { week -> Money in if case .waiting(let m) = week.state { return m } else { return .zero } }.sum()
            XCTAssertEqual(waiting + new.leftUntilSalary, sar(3200 + 300), "payday \(payday)")
        }
    }

    /// Any month, any order of buying, paying and answering: every riyal is in exactly one place.
    func testEveryRiyalIsInOnePlace() {
        var random = SystemRandomNumberGenerator()
        for round in 0..<400 {
            let lastDay = Int.random(in: 0..<32, using: &random)
            let now = calendar.date(byAdding: .hour, value: lastDay * 24 + 20, to: cycle.start)!
            func someDay() -> Date { calendar.date(byAdding: .hour, value: Int.random(in: 0...(lastDay * 24 + 19), using: &random), to: cycle.start)! }
            let spending = (0..<Int.random(in: 0...25, using: &random)).map { _ in DatedMoney(date: someDay(), amount: Money(halalas: Int.random(in: -3000...22_000, using: &random))) }
            let payments = (0..<3).map { ObligationPayment(id: $0, date: someDay(), amount: sar(Int.random(in: 1...900, using: &random)), category: Bool.random() ? "إيجار" : "شي") }
            let income = [DatedMoney(date: someDay(), amount: sar(Int.random(in: 0...400, using: &random)))]
            let input = month(spending: spending, payments: payments, income: income)

            var decisions: [LeftoverDecision] = []
            for day in 0...lastDay {
                let moment = calendar.date(byAdding: .hour, value: day * 24 + 20, to: cycle.start)!
                // Answers as they would really come: with only the messages known that day.
                let known = month(spending: spending.filter { $0.date <= moment }, payments: payments.filter { $0.date <= moment }, income: income.filter { $0.date <= moment })
                for week in plan(known, decisions, now: moment).waiting where Bool.random() {
                    decisions.append(decide(week, Bool.random() ? .savings : .nextWeek, at: moment))
                }
            }

            let result = plan(input, decisions, now: now)
            var total = result.leftUntilSalary + input.spent(from: cycle.start, to: cycle.end)
            for week in result.weeks { if case .waiting(let amount) = week.state { total += amount } }
            total += decisions.filter { $0.choice == .savings }.map(\.amount).sum()
            XCTAssertEqual(total, input.pool(before: cycle.end), "round \(round)")

            let current = result.current!
            let later = result.weeks.filter { $0.state == .upcoming }.map(\.allowance).sum()
            // This week and the later ones are the whole of what is left.
            if later != .zero || current.left >= .zero {
                XCTAssertEqual(max(current.left, .zero) + later, result.leftUntilSalary, "round \(round)")
            }
            XCTAssertLessThanOrEqual(result.leftToday, max(current.left, result.leftToday.isNegative ? .zero : current.left))
            for week in result.waiting { XCTAssertGreaterThan(week.left, .zero) }
        }
    }
}
