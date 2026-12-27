import XCTest

/// Taps through the inbox with made-up messages, and keeps a picture of each step.
final class InboxUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [mode]
        app.launch()
        return app
    }

    private func picture(_ name: String) {
        // Let sheets and rows finish moving.
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testAnsweringTeachesTheApp() {
        let app = launch("-demo")
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["NOOR STORE"].firstMatch.exists)
        picture("1-question")

        app.buttons["بقالة"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["confirmation"].label.contains("عمليتين"), "the two earlier ones were filed too")
        picture("2-answered")

        // Next question: the transfer, then the unreadable one.
        XCTAssertTrue(app.buttons["رجّع لي حصته"].waitForExistence(timeout: 5))
        picture("3-transfer")
        app.buttons["رجّع لي حصته"].tap()

        XCTAssertTrue(app.buttons["ملابس"].waitForExistence(timeout: 5))
        picture("4-unreadable")
        app.buttons["ملابس"].tap()

        XCTAssertTrue(app.staticTexts["question"].waitForNonExistence(timeout: 5))
        picture("5-sorted")
        app.buttons["وين راحت"].tap()
        picture("6-by-category")
        app.buttons["بالوقت"].tap()

        // Correcting one later.
        app.staticTexts["NOOR STORE"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["غيّر الجواب"].waitForExistence(timeout: 5))
        picture("7-correct")
        app.buttons["إغلاق"].tap()

        // The salary message alone is enough for the month to show.
        app.tabBars.buttons["الرئيسية"].tap()
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 5))
        picture("8-month")
    }

    func testEmptyInboxShowsHowToStart() {
        let app = launch("-demoEmpty")
        XCTAssertTrue(app.buttons["خلّها تدخل لحالها"].waitForExistence(timeout: 20))
        picture("9-empty")
        app.buttons["خلّها تدخل لحالها"].tap()
        XCTAssertTrue(app.buttons["إغلاق"].waitForExistence(timeout: 5))
        picture("10-setup")
        app.buttons["إغلاق"].tap()
        app.buttons["الصق رسايل عندك"].tap()
        XCTAssertTrue(app.textViews["pasteField"].waitForExistence(timeout: 5))
        picture("11-paste")
    }

    // MARK: - The week and the obligations

    func testWeekLeftoverAndObligations() {
        let app = launch("-demoWeeks")
        let home = app.tabBars.buttons["الرئيسية"]
        XCTAssertTrue(home.waitForExistence(timeout: 20), "step 1")
        home.tap()

        let question = app.staticTexts["leftoverQuestion"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), "step 2")
        let week = app.staticTexts["weekLeft"]
        let before = number(week.label)
        let leftover = number(question.label)
        XCTAssertGreaterThan(leftover, 0)
        picture("20-week-question")

        // To savings: this week stays the same. Undone, then to this week: exactly that much more.
        app.buttons["للادخار"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5), "step 3")
        XCTAssertFalse(question.exists)
        XCTAssertEqual(number(week.label), before)
        picture("21-to-savings")
        app.buttons["تراجع"].tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5), "step 4")
        app.buttons["زيدها على هالأسبوع"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5), "step 5")
        XCTAssertLessThanOrEqual(abs(number(week.label) - before - leftover), 1)
        XCTAssertTrue(app.staticTexts["confirmation"].waitForNonExistence(timeout: 15), "step 6")
        picture("22-home")

        app.buttons["كل أسابيع الشهر"].tap()
        XCTAssertTrue(app.staticTexts["من وين جا المبلغ؟"].waitForExistence(timeout: 5), "step 7")
        picture("23-weeks")
        app.buttons["إغلاق"].tap()

        // The gym was paid under another word. One tap stops it from counting twice.
        app.swipeUp()
        let gym = app.buttons["obligation-النادي"]
        XCTAssertTrue(gym.waitForExistence(timeout: 5), "step 8")
        XCTAssertTrue(app.buttons["unmatched"].exists, "step 9")
        picture("24-obligations")
        gym.tap()
        let yes = app.buttons["إيه، هذي دفعة النادي"]
        picture("25-obligation")
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "step 10")
        yes.tap()
        XCTAssertTrue(yes.waitForNonExistence(timeout: 5), "step 11")
        picture("26-linked")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(app.buttons["unmatched"].waitForNonExistence(timeout: 5), "step 12")

        app.buttons["obligation-النت"].tap()
        app.buttons["دفعته، وما له رسالة"].tap()
        XCTAssertTrue(app.buttons["تراجع، ما دفعته كامل للحين"].waitForExistence(timeout: 5), "step 13")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(app.buttons["obligation-النت"].waitForExistence(timeout: 5), "step 14")
        picture("27-obligations-after")
    }

    func testAffordUsesTheWeek() {
        let app = launch("-demoWeeks")
        let home = app.tabBars.buttons["الرئيسية"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        home.tap()
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 5))
        let left = number(app.staticTexts["weekLeft"].label)
        app.buttons["أقدر أشتريه؟"].tap()
        let price = app.textFields["0"].firstMatch
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        price.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        price.typeText(String(left + 100))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "ياخذ من الأسابيع الجاية")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(number(price.value as? String ?? ""), left + 100)
        picture("28-afford")
    }

    private func number(_ label: String) -> Int {
        Int(label.filter { $0.isASCII && $0.isNumber }) ?? -1
    }
}
