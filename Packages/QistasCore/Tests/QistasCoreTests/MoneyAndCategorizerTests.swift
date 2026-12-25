import XCTest
@testable import QistasCore

final class MoneyTests: XCTestCase {
    func testParsing() {
        XCTAssertEqual(Money(parsing: "250"), Money(halalas: 25000))
        XCTAssertEqual(Money(parsing: "249.85"), Money(halalas: 24985))
        XCTAssertEqual(Money(parsing: "0.75"), Money(halalas: 75))
        XCTAssertEqual(Money(parsing: "172.5-"), Money(halalas: -17250))
        XCTAssertEqual(Money(parsing: "-172.5"), Money(halalas: -17250))
        XCTAssertEqual(Money(parsing: "1,234.5"), Money(halalas: 123450))
        XCTAssertNil(Money(parsing: "abc"))
        XCTAssertNil(Money(parsing: "1.234"))
        XCTAssertNil(Money(parsing: ""))
    }

    func testUserInputWithArabicDigits() {
        XCTAssertEqual(Money(userInput: "٨٠٠"), Money(riyals: 800))
        XCTAssertEqual(Money(userInput: "١٢٫٥"), Money(halalas: 1250))
    }

    func testFormatting() {
        XCTAssertEqual(Money(halalas: 123450).formatted, "1,234.50")
        XCTAssertEqual(Money(riyals: 24).formatted, "24")
        XCTAssertEqual(Money(halalas: 57).formatted, "0.57")
        XCTAssertEqual(Money(riyals: -6500).formatted, "-6,500")
    }

    func testWholeRiyals() {
        XCTAssertEqual(Money(halalas: 123450).wholeFormatted, "1,235")
        XCTAssertEqual(Money(halalas: 123449).wholeFormatted, "1,234")
        XCTAssertEqual(Money(riyals: 7200).wholeFormatted, "7,200")
        XCTAssertEqual(Money(halalas: 49).wholeFormatted, "0")
        XCTAssertEqual(Money(halalas: -650049).wholeFormatted, "-6,500")
        XCTAssertEqual(Money(halalas: -150).roundedToRiyal, Money(riyals: -2))
    }

    func testRoundingUpDivision() {
        XCTAssertEqual(Money(riyals: 100).dividedRoundingUp(by: 3), Money(halalas: 3334))
    }
}

final class CategorizerTests: XCTestCase {
    func message(_ kind: TransactionKind, _ counterparty: String?) -> BankMessage {
        var m = BankMessage(kind: kind, amount: Money(riyals: 10))
        m.counterparty = counterparty
        return m
    }

    func testBuiltInRules() {
        let c = Categorizer()
        XCTAssertEqual(c.categorize(message(.onlinePurchase, "Tamara")), Categorization(category: "أقساط", bucket: .obligation, source: .builtIn))
        XCTAssertEqual(c.categorize(message(.onlinePurchase, "TABBY")).bucket, .obligation)
        XCTAssertEqual(c.categorize(message(.purchase, "PETROLY")).category, "بنزين")
        XCTAssertEqual(c.categorize(message(.purchase, "MUGHASIL M")).category, "غسيل سيارة")
        XCTAssertEqual(c.categorize(message(.purchase, "THE COFFE")), Categorization(category: "قهوة", bucket: .daily, source: .builtIn))
        XCTAssertEqual(c.categorize(message(.onlinePurchase, "barq")).category, "شحن برق")
    }

    func testDefaults() {
        let c = Categorizer()
        XCTAssertEqual(c.categorize(message(.purchase, "UNKNOWN SHOP")), Categorization(category: "أخرى", bucket: .daily, source: .unknown))
        XCTAssertEqual(c.categorize(message(.incomingTransfer, "فلان")).bucket, .review)
        XCTAssertEqual(c.categorize(message(.outgoingTransfer, "فلان")).bucket, .review)
        XCTAssertEqual(c.categorize(message(.ownAccountsTransfer, nil)).bucket, .transfer)
        XCTAssertEqual(c.categorize(message(.salary, nil)).bucket, .income)
        XCTAssertEqual(c.categorize(message(.declined, "APPLE.COM")).bucket, .ignored)
    }

    func testUserRuleWinsOverBuiltIn() {
        let c = Categorizer(userRules: [MerchantRule(keyword: "the coffe", category: "طلعات", bucket: .wish)])
        XCTAssertEqual(c.categorize(message(.purchase, "THE COFFE")), Categorization(category: "طلعات", bucket: .wish, source: .learned))
    }

    func testUserRuleForAPerson() {
        let c = Categorizer(userRules: [MerchantRule(keyword: "فلان الفلاني", category: "مصروف الأهل", bucket: .obligation)])
        XCTAssertEqual(c.categorize(message(.outgoingTransfer, "فلان الفلاني")).category, "مصروف الأهل")
    }
}
