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
            dailyBudget: Money(riyals: 1200),
            savingsTarget: Money(riyals: 2000),
            obligations: [
                PlannedObligation(name: "إيجار", category: "إيجار", monthlyAmount: Money(riyals: 800)),
                PlannedObligation(name: "بنزين", category: "بنزين", monthlyAmount: Money(riyals: 500)),
                PlannedObligation(name: "قسط", category: "أقساط", monthlyAmount: Money(riyals: 100)),
            ]
        )
    }

    func testPlannedWishBudget() {
        // 7000 - 1400 - 2000 - 1200
        XCTAssertEqual(plan.plannedWishBudget, Money(riyals: 2400))
    }

    func testSnapshotCountsOverspending() {
        let activity = CycleActivity(
            obligationPaidByCategory: ["بنزين": Money(riyals: 600), "رسوم بنكية": Money(riyals: 50)],
            dailySpent: Money(riyals: 300),
            wishSpent: Money(riyals: 100)
        )
        let cycle = PayCycle.containing(date(2026, 11, 29), payday: 25, calendar: calendar)
        let s = BudgetEngine.snapshot(plan: plan, activity: activity, cycle: cycle, today: date(2026, 11, 29), calendar: calendar)
        // committed = 800 + max(500, 600) + 100 + 50 (unplanned fee) = 1550
        XCTAssertEqual(s.committed, Money(riyals: 1550))
        // 7000 - 1550 - 2000 - 1200 - 100
        XCTAssertEqual(s.availableForWishes, Money(riyals: 2150))
        XCTAssertEqual(s.dailyRemaining, Money(riyals: 900))
        XCTAssertEqual(s.daysRemaining, 26)
        XCTAssertEqual(s.todayAllowance, Money(halalas: 90000 / 26))
    }

    func testDailyOverspendEatsWishes() {
        let activity = CycleActivity(dailySpent: Money(riyals: 1500))
        let cycle = PayCycle.containing(date(2026, 12, 20), payday: 25, calendar: calendar)
        let s = BudgetEngine.snapshot(plan: plan, activity: activity, cycle: cycle, today: date(2026, 12, 20), calendar: calendar)
        XCTAssertEqual(s.dailyOverspend, Money(riyals: 300))
        XCTAssertEqual(s.availableForWishes, Money(riyals: 2100))
        XCTAssertEqual(s.todayAllowance, .zero)
    }

    func snapshot(available riyals: Int) -> BudgetSnapshot {
        BudgetSnapshot(
            availableForWishes: Money(riyals: riyals), committed: .zero, obligationsPaid: .zero,
            dailyRemaining: .zero, todayAllowance: .zero, daysRemaining: 10, dailyOverspend: .zero
        )
    }

    func testAffordNow() {
        let r = BudgetEngine.canAfford(price: Money(riyals: 800), snapshot: snapshot(available: 2000), plan: plan)
        XCTAssertEqual(r.verdict, .buyNow)
        XCTAssertEqual(r.remainingAfter, Money(riyals: 1200))
    }

    func testAffordNowButTight() {
        let r = BudgetEngine.canAfford(price: Money(riyals: 1900), snapshot: snapshot(available: 2000), plan: plan)
        XCTAssertEqual(r.verdict, .buyNowTight)
    }

    func testWaitForNextCycle() {
        let r = BudgetEngine.canAfford(price: Money(riyals: 3000), snapshot: snapshot(available: 2000), plan: plan)
        XCTAssertEqual(r.verdict, .waitNextCycle)
    }

    func testWaitSeveralCycles() {
        // shortfall 6000 / 2400 per month → 3 months
        let r = BudgetEngine.canAfford(price: Money(riyals: 8000), snapshot: snapshot(available: 2000), plan: plan)
        XCTAssertEqual(r.verdict, .waitCycles(3))
    }

    func testTooFarBecomesAGoal() {
        let r = BudgetEngine.canAfford(price: Money(riyals: 20000), snapshot: snapshot(available: 2000), plan: plan)
        XCTAssertEqual(r.verdict, .makeItAGoal)
    }

    func testInstallments() {
        let r = BudgetEngine.canAfford(price: Money(riyals: 6000), snapshot: snapshot(available: 2000), plan: plan, installments: 4)
        XCTAssertEqual(r.installmentMonthly, Money(riyals: 1500))
        XCTAssertEqual(r.installmentFits, true)

        let tooBig = BudgetEngine.canAfford(price: Money(riyals: 12000), snapshot: snapshot(available: 2000), plan: plan, installments: 4)
        XCTAssertEqual(tooBig.installmentFits, false)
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
