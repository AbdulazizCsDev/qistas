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
        let yes = app.buttons["linkLikely"]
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
        XCTAssertGreaterThan(darkPixels(price), 60, "what was typed can be seen")
    }

    // MARK: - Correcting a payment

    /// A big instalment sits on a small bill. From that bill's screen it can go to none,
    /// come back, go to another obligation, or stop being one, and every number follows.
    func testMovingAWronglyLinkedPayment() {
        let app = launch("-demoInstalments")
        let home = app.tabBars.buttons["الرئيسية"]
        XCTAssertTrue(home.waitForExistence(timeout: 20), "home")
        home.tap()
        let internet = app.buttons["obligation-نت"], phone = app.buttons["obligation-جوال"]
        let payment = app.buttons["payment-480"]
        XCTAssertTrue(internet.waitForExistence(timeout: 5), "internet")
        XCTAssertTrue(internet.label.contains("تأكد"), "a payment far above the bill is pointed out: \(internet.label)")
        XCTAssertTrue(phone.label.contains("500"), "instalments nobody placed do not pay the phone: \(phone.label)")
        let weekBefore = number(app.staticTexts["weekLeft"].label)
        picture("40-home-wrong")

        internet.tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "payment")
        picture("41-obligation")
        payment.tap()
        XCTAssertTrue(app.buttons["link-none"].waitForExistence(timeout: 5), "choices")
        picture("42-choices")

        app.buttons["link-none"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5), "none")
        XCTAssertTrue(payment.waitForNonExistence(timeout: 5), "moved away")
        picture("43-none")
        app.buttons["تراجع"].tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "undone")

        payment.tap()
        XCTAssertTrue(app.buttons["link-جوال"].waitForExistence(timeout: 5), "choices again")
        app.buttons["link-جوال"].tap()
        XCTAssertTrue(payment.waitForNonExistence(timeout: 5), "moved to the phone")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(internet.waitForExistence(timeout: 5), "back home")
        XCTAssertTrue(internet.label.contains("100"), "the internet bill is unpaid again: \(internet.label)")
        XCTAssertTrue(phone.label.contains("480"), "the phone has it: \(phone.label)")
        // Only what is really owed is set aside now, so the week has more.
        XCTAssertGreaterThan(number(app.staticTexts["weekLeft"].label), weekBefore)
        picture("44-home-right")

        // Too big for the bill: asked first, and nothing moves on cancel.
        phone.tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "on the phone")
        payment.tap()
        XCTAssertTrue(app.buttons["link-نت"].waitForExistence(timeout: 5), "choices third")
        app.buttons["link-نت"].tap()
        XCTAssertTrue(app.buttons["إيه، هذي له"].waitForExistence(timeout: 5), "asked")
        picture("45-too-big")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.buttons["إيه، هذي له"].waitForNonExistence(timeout: 5), "cancelled")

        // Not an obligation at all: it becomes ordinary spending.
        let ordinary = app.buttons["notAnObligation"]
        for _ in 0..<3 where !ordinary.isHittable { app.swipeUp() }
        ordinary.tap()
        XCTAssertTrue(app.buttons["ملابس"].waitForExistence(timeout: 5), "grid")
        app.buttons["ملابس"].tap()
        XCTAssertTrue(payment.waitForNonExistence(timeout: 5), "gone from the phone")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(phone.waitForExistence(timeout: 5), "home at the end")
        XCTAssertTrue(phone.label.contains("500"), "the phone is unpaid: \(phone.label)")
        picture("46-home-end")
    }

    /// How much of an element is drawn in text color. A field can hold a value and show none.
    private func darkPixels(_ element: XCUIElement) -> Int {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        guard let context = CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixels.filter { $0 < 80 }.count
    }

    private func number(_ label: String) -> Int {
        Int(label.filter { $0.isASCII && $0.isNumber }) ?? -1
    }
}
