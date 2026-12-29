import XCTest
@testable import QistasCore

/// Made-up amounts, in the month of the design. 3 Jan 2027 is a Sunday.
final class CoverTests: XCTestCase {
    private let calendar = Calendar.riyadh
    private func sar(_ riyals: Int) -> Money { Money(riyals: riyals) }
    private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: month >= 11 ? 2026 : 2027, month: month, day: day, hour: hour))!
    }
    private var now: Date { day(1, 6, 13) }

    private func month(_ spending: [(Int, Int)] = [], covers: [Cover] = [], savings: Int = 1000, surprises: Int = 0) -> MonthInput {
        MonthInput(
            cycle: PayCycle.containing(now, payday: 25),
            plan: BudgetPlan(
                salary: sar(8000), savingsTarget: sar(savings), surprises: sar(surprises),
                obligations: [PlannedObligation(name: "كلها", category: "كلها", monthlyAmount: sar(2800))]
            ),
            spending: [DatedMoney(date: day(12, 30), amount: sar(1340)), DatedMoney(date: day(1, 4), amount: sar(340))]
                + spending.map { DatedMoney(date: day(1, $0.0), amount: sar($0.1)) },
            covers: covers
        )
    }

    private func read(_ month: MonthInput, _ now: Date? = nil) -> (plan: WeekPlan, picture: MonthPicture) {
        let now = now ?? self.now
        let plan = WeekPlan(month, decisions: [], moved: [], askingSince: .distantFuture, now: now)
        return (plan, MonthPicture(plan, month: month, now: now)!)
    }

    private func addsUp(_ p: MonthPicture, line: UInt = #line) {
        XCTAssertEqual(
            p.income, p.obligations + p.savings + p.surprises + p.covered + p.spentBefore + p.waiting + p.week.spent + max(p.week.left, .zero) + p.later, line: line
        )
    }

    func testLeftOnTheWeek() {
        let (plan, picture) = read(month([(6, 300)]))
        XCTAssertEqual(picture.week.left, sar(270))
        XCTAssertEqual(plan.weeks.suffix(2).map(\.allowance), [910, 1040].map(sar))
        // Saying so changes nothing.
        XCTAssertEqual(read(month(covers: [Cover(date: day(1, 6), amount: sar(300), source: .week)])).plan, plan)
    }

    func testLaterWeeksCarryIt() {
        let (plan, picture) = read(month(covers: [Cover(date: day(1, 6), amount: sar(300), source: .laterWeeks)]))
        XCTAssertEqual(picture.week.allowance, sar(910))
        XCTAssertEqual(picture.week.left, sar(570), "this week does not feel it")
        XCTAssertEqual(picture.week.days[3].spent, .zero)
        XCTAssertEqual(plan.weeks.suffix(2).map(\.allowance), [770, 880].map(sar))
        XCTAssertEqual(picture.savings, sar(1000))
        XCTAssertEqual(picture.covered, sar(300))
        addsUp(picture)

        // The same money is gone when the next week begins, and only once.
        let next = read(month(covers: [Cover(date: day(1, 6), amount: sar(300), source: .laterWeeks)]), day(1, 10)).plan
        XCTAssertEqual(next.leftUntilSalary, sar(8000 - 2800 - 1000 - 1340 - 340 - 300))
    }

    func testSavingsCarryIt() {
        let (plan, picture) = read(month(covers: [Cover(date: day(1, 6), amount: sar(300), source: .savings)]))
        XCTAssertEqual(picture.week.left, sar(570))
        XCTAssertEqual(plan.weeks.suffix(2).map(\.allowance), [910, 1040].map(sar))
        XCTAssertEqual(picture.savings, sar(700))
        addsUp(picture)
    }

    func testSavingsLoweredBelowWhatTheyPaidForAreNotFreeMoney() {
        let covers = [Cover(date: day(1, 6), amount: sar(300), source: .savings)]
        let (_, picture) = read(month(covers: covers, savings: 100))
        XCTAssertEqual(picture.savings, .zero)
        addsUp(picture)
        // 200 more than was planned to be saved has to come from the weeks.
        let whole = read(month(covers: covers, savings: 300)).plan.leftUntilSalary
        XCTAssertEqual(read(month(covers: covers, savings: 100)).plan.leftUntilSalary, whole)
    }

    func testTheLastWeekCarriesItsOwn() {
        let cover = [Cover(date: day(1, 20), amount: sar(300), source: .laterWeeks)]
        let (plan, picture) = read(month(covers: cover), day(1, 20, 13))
        XCTAssertEqual(plan.current?.spent, sar(300))
        XCTAssertEqual(plan.current?.passedOn, .zero)
        XCTAssertEqual(picture.week.days.map(\.spent).sum(), sar(300))
        addsUp(picture)
    }

    func testAPaymentOfAFinishedWeek() {
        // Taken off it, its money goes to the weeks that are left.
        let before = read(month([(4, 220)]), day(1, 11)).plan
        let after = read(month(covers: [Cover(date: day(1, 4), amount: sar(220), source: .savings)]), day(1, 11)).plan
        XCTAssertEqual(after.leftUntilSalary - before.leftUntilSalary, sar(220))
    }

    func testSurprisesAreSetAsideFromTheWeeks() {
        let (plan, picture) = read(month(surprises: 550))
        XCTAssertEqual(picture.week.allowance, sar(735))
        XCTAssertEqual(picture.week.left, sar(395))
        XCTAssertEqual(plan.weeks.suffix(2).map(\.allowance), [735, 840].map(sar))
        XCTAssertEqual(picture.surprises, sar(550))
        addsUp(picture)
    }

    func testAnyMixAddsUp() {
        for (later, saved, spent, pot) in [(0, 0, 0, 0), (1900, 1000, 500, 0), (333, 77, 911, 123), (50, 1200, 3000, 400)] {
            for today in 25...55 {
                let now = calendar.date(byAdding: .day, value: today - 25, to: day(12, 25, 13))!
                let input = month([(6, spent)], covers: [
                    Cover(date: day(1, 5), amount: Money(halalas: later * 100 + 37), source: .laterWeeks),
                    Cover(date: day(12, 28), amount: sar(saved), source: .savings),
                ], surprises: pot)
                let (plan, picture) = read(input, now)
                addsUp(picture)
                XCTAssertEqual(
                    plan.leftUntilSalary,
                    input.pool(before: input.cycle.end) - plan.weeks.map { $0.spent + $0.passedOn }.sum(), "day \(today)"
                )
            }
        }
    }

    func testBigPayments() {
        let week = read(month()).picture.week // 130 a day
        XCTAssertFalse(week.isBig(sar(190)))
        XCTAssertTrue(week.isBig(sar(195)))
        var small = week
        small.allowance = sar(180)
        XCTAssertFalse(small.isBig(sar(60)), "never about a small one")
        XCTAssertTrue(small.isBig(sar(130)))
    }

    func testWhatTheWeekChangedAfterIt() {
        let input = month([(6, 700)])
        let start = day(1, 3, 0)
        XCTAssertEqual(read(input).plan.weeks.suffix(2).map(\.allowance).sum(), sar(1820))
        XCTAssertEqual(read(input.without(spendingSince: start)).plan.weeks.suffix(2).map(\.allowance), [910, 1040].map(sar))
    }

    // MARK: - The surprise fund

    private let salaries = SalaryCalendar(payday: 25, payments: [])
    private func fund(_ settings: [(Date, Int)], used: [(Date, Int)] = [], on date: Date, _ calendar: SalaryCalendar? = nil) -> SurpriseFund {
        let salaries = calendar ?? self.salaries
        return SurpriseFund(
            settings: settings.map { .init(monthStart: salaries.cycle(containing: $0.0).start, amount: sar($0.1)) },
            used: used.map { DatedMoney(date: $0.0, amount: sar($0.1)) }, salaries: salaries, cycle: salaries.cycle(containing: date)
        )
    }

    func testFundBeginsWithTheNextSalaryAndRollsOver() {
        let set = [(day(12, 29), 550)]
        let now = fund(set, on: day(12, 30))
        XCTAssertEqual(now.fromThisSalary, .zero, "this month stays as it is")
        XCTAssertEqual(now.next, sar(550))
        XCTAssertFalse(now.isOpen)

        let used = [(day(1, 28), 300)]
        let first = fund(set, used: used, on: day(1, 29))
        XCTAssertEqual(first.fromThisSalary, sar(550))
        XCTAssertEqual(first.balance, sar(250))
        let second = fund(set, used: used, on: day(2, 26))
        XCTAssertEqual(second.carried, sar(250))
        XCTAssertEqual(second.balance, sar(800))
    }

    func testFundAmountChangesFromTheNextSalaryOnly() {
        let set = [(day(11, 26), 500), (day(1, 28), 200)]
        XCTAssertEqual(fund(set, on: day(1, 29)).fromThisSalary, sar(500))
        XCTAssertEqual(fund(set, on: day(1, 29)).next, sar(200))
        XCTAssertEqual(fund(set, on: day(2, 26)).fromThisSalary, sar(200))
        XCTAssertEqual(fund(set, on: day(2, 26)).balance, sar(500 + 500 + 200))
        // Stopped: nothing new, and what is in it stays his.
        let stopped = fund([(day(11, 26), 500), (day(12, 28), 0)], on: day(2, 26))
        XCTAssertEqual(stopped.fromThisSalary, .zero)
        XCTAssertEqual(stopped.balance, sar(500))
        XCTAssertTrue(stopped.isOpen)
    }

    func testFundSurvivesASalaryThatMovesTheMonth() {
        // Set when the month was thought to begin on the 25th. Its salary turns out to have
        // come on the 27th, and the next one comes early.
        let real = SalaryCalendar(payday: 25, payments: [SalaryPayment(date: day(12, 27), amount: sar(8000)), SalaryPayment(date: day(1, 22), amount: sar(8000))])
        let setting = [SurpriseFund.Setting(monthStart: day(12, 25, 0), amount: sar(550))]
        func at(_ date: Date) -> SurpriseFund { SurpriseFund(settings: setting, used: [], salaries: real, cycle: real.cycle(containing: date)) }
        XCTAssertEqual(at(day(12, 29)).fromThisSalary, .zero)
        XCTAssertEqual(at(day(1, 23)).fromThisSalary, sar(550))
        XCTAssertEqual(at(day(1, 23)).carried, .zero)
    }
}
