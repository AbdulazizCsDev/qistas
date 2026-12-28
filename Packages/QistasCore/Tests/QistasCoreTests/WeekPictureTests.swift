import XCTest
@testable import QistasCore

final class WeekPictureTests: XCTestCase {
    private let calendar = Calendar.riyadh
    private func day(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2027) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// The month in the design he chose, with made-up amounts.
    private func drawnMonth(_ more: [(Int, Int)] = []) -> MonthInput {
        let obligations = [("السكن", 1500), ("بنزين", 360), ("النت", 240), ("النادي", 230), ("الجوال", 120), ("قسط", 350)]
            .map { PlannedObligation(name: $0.0, category: $0.0, monthlyAmount: Money(riyals: $0.1)) }
        let spending = [(3, 92), (3, 18), (4, 64), (5, 37), (5, 21), (5, 78), (6, 18), (6, 12)] + more
        return MonthInput(
            cycle: PayCycle.containing(day(1, 6), payday: 25),
            plan: BudgetPlan(salary: Money(riyals: 8000), savingsTarget: Money(riyals: 1000), obligations: obligations),
            spending: [DatedMoney(date: day(12, 30, year: 2026), amount: Money(riyals: 1340))]
                + spending.map { DatedMoney(date: day(1, $0.0), amount: Money(riyals: $0.1)) }
        )
    }

    private func picture(_ month: MonthInput, now: Date) -> MonthPicture {
        let plan = WeekPlan(month, decisions: [], moved: [], askingSince: .distantFuture, now: now)
        return MonthPicture(plan, month: month, now: now)!
    }

    func testTheDrawnWeek() {
        let picture = picture(drawnMonth(), now: day(1, 6, 13))
        XCTAssertEqual(picture.week.allowance, Money(riyals: 910))
        XCTAssertEqual(picture.week.left, Money(riyals: 570))
        XCTAssertEqual(picture.week.days.map(\.spent), [110, 64, 136, 30, 0, 0, 0].map { Money(riyals: $0) })
        XCTAssertEqual(picture.week.days.map(\.room), [nil, nil, nil, 120, 150, 150, 150].map { $0.map { Money(riyals: $0) } })
        XCTAssertEqual(picture.week.days.map(\.isToday), [false, false, false, true, false, false, false])
        XCTAssertEqual(picture.obligations, Money(riyals: 2800))
        XCTAssertEqual(picture.spentBefore, Money(riyals: 1340))
        XCTAssertEqual(picture.later, Money(riyals: 1950))
    }

    func testABigPurchaseTodayLeavesTheRestToTheDaysAfter() {
        let week = picture(drawnMonth([(6, 250)]), now: day(1, 6, 13)).week
        XCTAssertEqual(week.left, Money(riyals: 320))
        XCTAssertEqual(week.days.suffix(4).map(\.room), [0, 106, 107, 107].map { Money(riyals: $0) })
    }

    func testAWeekSpentOverHasNoRoom() {
        let picture = picture(drawnMonth([(6, 700)]), now: day(1, 6, 13))
        XCTAssertEqual(picture.week.left, Money(riyals: -130))
        XCTAssertEqual(picture.week.days.compactMap(\.room).sum(), .zero)
        XCTAssertEqual(picture.later, Money(riyals: 1820))
    }

    func testLastDayGetsAllThatIsLeft() {
        let week = picture(drawnMonth(), now: day(1, 9, 13)).week
        XCTAssertEqual(week.roomToday, Money(riyals: 570))
    }

    func testWholePartsAddUp() {
        XCTAssertEqual(Money.whole([1250, 1250].map { Money(halalas: $0) }), [13, 12].map { Money(riyals: $0) })
        XCTAssertEqual(Money.whole([-1250, 5000].map { Money(halalas: $0) }).sum(), Money(halalas: 3750).roundedToRiyal)
    }

    /// Whatever the month looks like, what the screens show adds up and agrees with the plan.
    func testEveryPictureAddsUp() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<1500 {
            func any(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
            let cycle = PayCycle.containing(day(any(1...12), any(1...28)), payday: any(1...31))
            let length = Int(cycle.end.timeIntervalSince(cycle.start))
            let now = cycle.start.addingTimeInterval(Double(any(0...(length - 1))))
            func before() -> Date { cycle.start.addingTimeInterval(Double(any(0...Int(now.timeIntervalSince(cycle.start))))) }
            let obligations = (0..<any(0...5)).map { PlannedObligation(name: "ل\($0)", category: "ل\($0)", monthlyAmount: Money(halalas: any(0...150_000))) }
            let month = MonthInput(
                cycle: cycle,
                plan: BudgetPlan(salary: Money(halalas: any(100_000...1_500_000)), savingsTarget: Money(halalas: any(0...150_000)), obligations: obligations),
                payments: (0..<any(0...4)).map { ObligationPayment(id: $0, date: before(), amount: Money(halalas: any(1...90_000)), category: "ل\($0)") },
                spending: (0..<any(0...30)).map { _ in DatedMoney(date: before(), amount: Money(halalas: any(-9_000...40_000))) },
                extraIncome: (0..<any(0...2)).map { _ in DatedMoney(date: before(), amount: Money(halalas: any(1...80_000))) }
            )
            // Answer some of the finished weeks, and bring something from the month before.
            let open = WeekPlan(month, decisions: [], moved: [], askingSince: .distantPast, now: now)
            var decisions = [LeftoverDecision(
                weekStart: cycle.start.addingTimeInterval(-7 * 86_400), weekEnd: cycle.start, amount: Money(riyals: any(1...300)),
                choice: .nextWeek, decidedAt: cycle.start
            )]
            for week in open.waiting where Bool.random(using: &random) {
                guard case .waiting(let amount) = week.state else { continue }
                decisions.append(LeftoverDecision(weekStart: week.start, weekEnd: week.end, amount: amount, choice: Bool.random(using: &random) ? .savings : .nextWeek, decidedAt: now))
            }
            let moved = decisions.filter { $0.choice == .nextWeek }.map { DatedMoney(date: max($0.decidedAt, $0.weekEnd), amount: $0.amount) }
            let plan = WeekPlan(month, decisions: decisions, moved: moved, askingSince: .distantPast, now: now)
            guard let picture = MonthPicture(plan, month: month, now: now) else { return XCTFail("no picture") }
            let week = picture.week

            XCTAssertEqual(week.allowance, week.spent + week.left)
            XCTAssertEqual(week.days.map(\.spent).sum(), week.spent)
            XCTAssertEqual(week.days.compactMap(\.room).sum(), max(week.left, .zero))
            XCTAssertEqual(week.days.filter(\.isToday).count, 1)
            XCTAssertLessThanOrEqual((week.left - plan.current!.left).magnitude, Money(riyals: 1))
            let parts = picture.obligations + picture.savings + picture.spentBefore + picture.waiting + week.spent + max(week.left, .zero) + picture.later
            XCTAssertEqual(picture.income, parts)
            // Only rounding stands between the last part and what the plan says is left.
            let planned = plan.leftUntilSalary - max(plan.current!.left, .zero)
            XCTAssertLessThanOrEqual((picture.later - planned).magnitude, Money(riyals: 5), "\(picture) \(plan)")
        }
    }
}
