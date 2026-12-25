import XCTest
@testable import QistasCore

/// All amounts are made up.
final class SalaryCalendarTests: XCTestCase {
    let calendar = Calendar.riyadh

    func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func pay(_ y: Int, _ m: Int, _ d: Int, _ riyals: Int = 5000) -> SalaryPayment {
        SalaryPayment(date: day(y, m, d, 1, 5), amount: Money(riyals: riyals))
    }

    func cycle(_ payday: Int, _ payments: [SalaryPayment], on date: Date) -> PayCycle {
        SalaryCalendar(payday: payday, payments: payments).cycle(containing: date)
    }

    func testSalaryADayEarlyBeginsTheMonth() {
        let c = cycle(25, [pay(2026, 12, 24)], on: day(2026, 12, 24, 15))
        XCTAssertEqual(c, PayCycle(start: day(2026, 12, 24), end: day(2027, 1, 25)))
        XCTAssertEqual(cycle(25, [pay(2026, 12, 24)], on: day(2026, 12, 23, 23)),
                       PayCycle(start: day(2026, 11, 25), end: day(2026, 12, 24)))
    }

    func testSettingThePaydayTo24ByHandChangesNothing() {
        let payments = [pay(2026, 12, 24)]
        for date in [day(2026, 12, 24, 9), day(2026, 12, 25, 9), day(2027, 1, 10)] {
            XCTAssertEqual(cycle(24, payments, on: date).start, day(2026, 12, 24))
            XCTAssertEqual(cycle(25, payments, on: date).start, day(2026, 12, 24))
        }
    }

    func testEarlyForAHoliday() {
        XCTAssertEqual(cycle(25, [pay(2027, 3, 16)], on: day(2027, 3, 17)),
                       PayCycle(start: day(2027, 3, 16), end: day(2027, 4, 25)))
    }

    func testLateSalaryBeginsWhenItArrives() {
        let payments = [pay(2026, 12, 24), pay(2027, 1, 28)]
        XCTAssertEqual(cycle(25, payments, on: day(2027, 1, 27)).start, day(2026, 12, 24))
        XCTAssertEqual(cycle(25, payments, on: day(2027, 1, 28)), PayCycle(start: day(2027, 1, 28), end: day(2027, 2, 25)))
    }

    func testLateIntoTheNextMonth() {
        XCTAssertEqual(cycle(30, [pay(2027, 2, 2)], on: day(2027, 2, 3)).start, day(2027, 2, 2))
        XCTAssertEqual(cycle(1, [pay(2026, 12, 30)], on: day(2026, 12, 31)),
                       PayCycle(start: day(2026, 12, 30), end: day(2027, 2, 1)))
    }

    func testMonthsWithoutAMessageUseTheExpectedDay() {
        for month in 1...12 {
            for date in [day(2027, month, 3), day(2027, month, 25), day(2027, month, 28)] {
                XCTAssertEqual(cycle(25, [], on: date), PayCycle.containing(date, payday: 25))
                XCTAssertEqual(cycle(31, [], on: date), PayCycle.containing(date, payday: 31))
            }
        }
        // A message two months ago does not move this month.
        XCTAssertEqual(cycle(25, [pay(2026, 10, 23)], on: day(2026, 12, 26)).start, day(2026, 12, 25))
    }

    /// Whatever mix of early, late and missing salaries, walking day by day gives months
    /// that follow each other with no gap and no overlap.
    func testNoDayIsSkippedOrCountedTwice() {
        let payments = [pay(2026, 12, 24), pay(2027, 1, 28), pay(2027, 3, 16), pay(2027, 5, 25), pay(2027, 6, 30), pay(2027, 7, 20)]
        for payday in [1, 20, 24, 25, 28, 31] {
            let salaries = SalaryCalendar(payday: payday, payments: payments)
            var date = day(2026, 11, 1)
            var current = salaries.cycle(containing: date)
            while date < day(2027, 12, 1) {
                let c = salaries.cycle(containing: date)
                XCTAssertTrue(c.contains(date), "\(payday) \(date)")
                if c != current {
                    XCTAssertEqual(c.start, current.end, "\(payday) \(date)")
                    XCTAssertEqual(c.start, date, "\(payday)")
                    current = c
                }
                date = calendar.date(byAdding: .day, value: 1, to: date)!
            }
        }
    }

    func testBonusDoesNotBeginAMonth() {
        let salary = pay(2026, 12, 24), before = pay(2026, 11, 25)
        for bonus in [pay(2026, 12, 27, 2000), pay(2026, 12, 21, 9000), pay(2027, 1, 8, 5000), pay(2027, 1, 16, 1000)] {
            let salaries = SalaryCalendar(payday: 25, payments: [bonus, before, salary])
            XCTAssertTrue(salaries.isSalary(salary))
            XCTAssertFalse(salaries.isSalary(bonus), "\(bonus)")
            XCTAssertEqual(salaries.cycle(containing: day(2027, 1, 18)).start, day(2026, 12, 24), "\(bonus)")
            XCTAssertEqual(salaries.latest, salary)
        }
    }

    func testSmallerSalaryOnPaydayIsStillTheSalary() {
        let reduced = pay(2026, 12, 26, 1500)
        XCTAssertTrue(SalaryCalendar(payday: 25, payments: [pay(2026, 11, 25), reduced]).isSalary(reduced))
    }

    func testOutgoingOrChattedSalaryIsNotTheSalary() {
        let parser = RajhiSMSParser()
        XCTAssertEqual(parser.parse("حوالة داخلية صادرة بـSR 1500\nمن1111\nلـ7777;راتب السائق\n26/12/25 01:30")?.kind, .outgoingTransfer)
        XCTAssertNil(parser.parse("نزل الراتب؟ أبيك تحول لي SR 50"))
        XCTAssertEqual(parser.parse("حوالة واردة راتب\nمبلغ:SAR 5000\nالى:1111\n24/12/26 01:05")?.kind, .salary)
    }
}
