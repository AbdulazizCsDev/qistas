import XCTest
@testable import QistasCore

/// Sample figures only; they are not anyone's real budget.
final class BudgetEngineTests: XCTestCase {
    let calendar = Calendar.riyadh

    func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testCycleAfterPayday() {
        let cycle = PayCycle.containing(date(2026, 11, 29), payday: 25, calendar: calendar)
        XCTAssertEqual(cycle.start, date(2026, 11, 25))
        XCTAssertEqual(cycle.end, date(2026, 12, 25))
        XCTAssertEqual(cycle.daysRemaining(from: date(2026, 11, 29), calendar: calendar), 26)
    }

    func testCycleBeforePayday() {
        let cycle = PayCycle.containing(date(2026, 11, 10), payday: 25, calendar: calendar)
        XCTAssertEqual(cycle.start, date(2026, 10, 25))
        XCTAssertEqual(cycle.end, date(2026, 11, 25))
    }

    func testPaydayClampedInShortMonth() {
        let cycle = PayCycle.containing(date(2027, 2, 28), payday: 31, calendar: calendar)
        XCTAssertEqual(cycle.start, date(2027, 2, 28))
        XCTAssertEqual(cycle.end, date(2027, 3, 31))
    }

    func testCycleAcrossYearEnd() {
        let cycle = PayCycle.containing(date(2027, 1, 3), payday: 25, calendar: calendar)
        XCTAssertEqual(cycle.start, date(2026, 12, 25))
        XCTAssertEqual(cycle.end, date(2027, 1, 25))
    }

    var plan: BudgetPlan {
        BudgetPlan(
            salary: Money(riyals: 7000),
            savingsTarget: Money(riyals: 2000),
            obligations: [
                PlannedObligation(name: "إيجار", category: "إيجار", monthlyAmount: Money(riyals: 800)),
                PlannedObligation(name: "بنزين", category: "بنزين", monthlyAmount: Money(riyals: 500)),
                PlannedObligation(name: "قسط", category: "أقساط", monthlyAmount: Money(riyals: 100)),
            ]
        )
    }

    func testPlannedSpending() {
        // 7000 - 1400 - 2000
        XCTAssertEqual(plan.plannedSpending, Money(riyals: 3600))
        XCTAssertEqual(plan.plannedWeek, Money(riyals: 840))
    }

    /// 6 Dec 2026 is a Sunday. From 25 Nov: 25-28, 29-5, 6-12, 13-19, 20-24.
    func weeks(spent riyals: Int, on now: Date) -> WeekPlan {
        let cycle = PayCycle(start: date(2026, 11, 25), end: date(2026, 12, 25))
        let month = MonthInput(cycle: cycle, plan: plan, spending: [DatedMoney(date: now, amount: Money(riyals: riyals))])
        return WeekPlan(month, decisions: [], moved: [], askingSince: date(2027, 1, 1), now: now)
    }

    func afford(_ riyals: Int, installments: Int? = nil) -> AffordabilityResult {
        // Nothing spent for the first 11 days, so 3600 for 19 days: 1326 this week, 2274 after it.
        BudgetEngine.canAfford(price: Money(riyals: riyals), weeks: weeks(spent: 0, on: date(2026, 12, 6)), plan: plan, installments: installments)
    }

    func testAffordNow() {
        let r = afford(500)
        XCTAssertEqual(r.verdict, .buyNow)
        XCTAssertEqual(r.weekAfter, Money(riyals: 826))
    }

    func testAffordNowButTight() { XCTAssertEqual(afford(1200).verdict, .buyNowTight) }

    /// The answer says what the weeks after this one really become once the price is recorded.
    func testAffordFromLaterWeeksMatchesWhatHappensNext() {
        let r = afford(2000)
        guard case .buyNowFromLaterWeeks(let before, let after) = r.verdict else { return XCTFail("\(r.verdict)") }
        let next = weeks(spent: 0, on: date(2026, 12, 6)).weeks[3]
        let nextAfterBuying = weeks(spent: 2000, on: date(2026, 12, 6)).weeks[3]
        XCTAssertLessThanOrEqual((before - next.allowance).magnitude, Money(riyals: 1))
        XCTAssertLessThanOrEqual((after - nextAfterBuying.allowance).magnitude, Money(riyals: 1))
        XCTAssertEqual(r.monthAfter, Money(riyals: 1600))
    }

    func testWaiting() {
        XCTAssertEqual(afford(5000).verdict, .waitNextCycle)
        XCTAssertEqual(afford(13000).verdict, .waitCycles(3))
        XCTAssertEqual(afford(20000).verdict, .makeItAGoal)
    }

    func testInstallments() {
        let r = afford(12000, installments: 4)
        XCTAssertEqual(r.installmentMonthly, Money(riyals: 3000))
        XCTAssertEqual(r.installmentFits, true)
        XCTAssertEqual(afford(16000, installments: 4).installmentFits, false)
    }

    func testGoalsFillInPriorityOrder() {
        let goals = [
            SavingsGoal(id: "pc", name: "كمبيوتر", target: Money(riyals: 15000), saved: .zero, priority: 3),
            SavingsGoal(id: "phone", name: "جوال", target: Money(riyals: 6000), saved: .zero, priority: 1),
            SavingsGoal(id: "car", name: "سيارة", target: Money(riyals: 2000), saved: .zero, priority: 2),
        ]
        let p = BudgetEngine.project(goals: goals, monthlySavings: Money(riyals: 2000))
        XCTAssertEqual(p.map(\.id), ["phone", "car", "pc"])
        XCTAssertEqual(p.map(\.monthsFromNow), [3, 4, 12])
    }

    func testGoalsWithoutSavingsHaveNoDate() {
        let goals = [SavingsGoal(id: "a", name: "a", target: Money(riyals: 100), saved: .zero, priority: 1)]
        XCTAssertEqual(BudgetEngine.project(goals: goals, monthlySavings: .zero).first?.monthsFromNow, .some(nil))
    }
}
