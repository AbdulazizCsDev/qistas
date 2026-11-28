import XCTest
@testable import QistasCore

/// All account numbers, card numbers and people's names here are made up.
/// The layout of each message matches real Al Rajhi notifications.
final class RajhiSMSParserTests: XCTestCase {
    let parser = RajhiSMSParser()
    let calendar = Calendar.riyadh

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testPointOfSalePurchase() throws {
        let sms = "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR 24\nلـTHE COFFE\n28/11/26 18:40"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .purchase)
        XCTAssertEqual(m.amount, Money(riyals: 24))
        XCTAssertEqual(m.card, "1234")
        XCTAssertEqual(m.cardLabel, "مدى-ابل باي")
        XCTAssertEqual(m.counterparty, "THE COFFE")
        XCTAssertEqual(m.date, date(2026, 11, 28, 18, 40))
    }

    func testPurchaseWithTimeBeforeDate() throws {
        let sms = "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR 34.78\nلـHealth Ho\n23:10 22/11/26"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.amount, Money(halalas: 3478))
        XCTAssertEqual(m.counterparty, "Health Ho")
        XCTAssertEqual(m.date, date(2026, 11, 22, 23, 10))
    }

    func testOnlinePurchase() throws {
        let sms = "شراء انترنت بـSR 389.40\nعبر1234;مدى-ابل باي\nمن1111\nلـTamara\n28/11/26 06:30"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .onlinePurchase)
        XCTAssertEqual(m.amount, Money(halalas: 38940))
        XCTAssertEqual(m.card, "1234")
        XCTAssertEqual(m.fromAccount, "1111")
        XCTAssertEqual(m.counterparty, "Tamara")
        XCTAssertEqual(m.date, date(2026, 11, 28, 6, 30))
    }

    func testIncomingSameBankTransfer() throws {
        let sms = "حوالة داخلية واردة بـSR 390\nلـ1111\nمن5555;مؤسسة تجريبية للتجارة\n26/11/28 06:27"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .incomingTransfer)
        XCTAssertEqual(m.scope, .sameBank)
        XCTAssertEqual(m.amount, Money(riyals: 390))
        XCTAssertEqual(m.toAccount, "1111")
        XCTAssertEqual(m.counterparty, "مؤسسة تجريبية للتجارة")
        XCTAssertEqual(m.counterpartyAccount, "5555")
        XCTAssertEqual(m.date, date(2026, 11, 28, 6, 27))
    }

    func testIncomingLocalTransfer() throws {
        let sms = "حوالة محلية واردة بـSR 72\nلـ1111\nمن6666;فلان بن فلان\n26/11/22 22:57"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .incomingTransfer)
        XCTAssertEqual(m.scope, .local)
        XCTAssertEqual(m.counterparty, "فلان بن فلان")
        XCTAssertEqual(m.date, date(2026, 11, 22, 22, 57))
    }

    func testOutgoingTransferWithMessageFee() throws {
        let sms = "حوالة داخلية صادرة بـSR 100\nمن1111\nرسوم الرسالة الاختيارية SR 0.57\nلـ7777;فلان الفلاني\n26/11/25 01:30"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .outgoingTransfer)
        XCTAssertEqual(m.amount, Money(riyals: 100))
        XCTAssertEqual(m.fee, Money(halalas: 57))
        XCTAssertEqual(m.total, Money(halalas: 10057))
        XCTAssertEqual(m.fromAccount, "1111")
        XCTAssertEqual(m.counterparty, "فلان الفلاني")
        XCTAssertEqual(m.counterpartyAccount, "7777")
        XCTAssertEqual(m.date, date(2026, 11, 25, 1, 30))
    }

    func testOutgoingLocalTransferWithFeeAfterName() throws {
        let sms = "حوالة محلية صادرة بـSR 31\nمن1111\nلـ6666;فلان بن فلان\nرسوم:SR 0.58\n26/11/15 22:01"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .outgoingTransfer)
        XCTAssertEqual(m.scope, .local)
        XCTAssertEqual(m.amount, Money(riyals: 31))
        XCTAssertEqual(m.fee, Money(halalas: 58))
        XCTAssertEqual(m.date, date(2026, 11, 15, 22, 1))
    }

    func testSalary() throws {
        let sms = "حوالة واردة راتب\nمبلغ:SAR 6450.30\nالى:1111\n25/11/26 01:05"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .salary)
        XCTAssertEqual(m.amount, Money(halalas: 645030))
        XCTAssertEqual(m.toAccount, "1111")
        XCTAssertEqual(m.date, date(2026, 11, 25, 1, 5))
    }

    func testTransferBetweenOwnAccounts() throws {
        let sms = "حوالة بين حساباتك\nمبلغ:SR 75\nمن:2222\nالى:1111\n26/11/15 23:14"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .ownAccountsTransfer)
        XCTAssertEqual(m.amount, Money(riyals: 75))
        XCTAssertEqual(m.fromAccount, "2222")
        XCTAssertEqual(m.toAccount, "1111")
        XCTAssertEqual(m.date, date(2026, 11, 15, 23, 14))
    }

    func testAnnualCardFee() throws {
        let sms = "خصم رسوم سنوية\nبطاقة: 8888 فيزا\nالمبلغ والضريبه: SAR 172.50\nرصيد: -SAR 172.5\nفي: 18/11/26 17:13"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .fee)
        XCTAssertEqual(m.amount, Money(halalas: 17250))
        XCTAssertEqual(m.card, "8888")
        XCTAssertEqual(m.cardLabel, "فيزا")
        XCTAssertEqual(m.date, date(2026, 11, 18, 17, 13))
    }

    func testDeclinedPurchase() throws {
        let sms = "تم رفض العملية: الرصيد غير كافٍ.\nالعملية: شراء\nالبطاقة: 3333\nالمبلغ: SAR 17.99\nالحساب: APPLE.COM\nالتاريخ: 21:05 20/11/26"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.kind, .declined)
        XCTAssertEqual(m.kind.direction, .neutral)
        XCTAssertEqual(m.amount, Money(halalas: 1799))
        XCTAssertEqual(m.card, "3333")
        XCTAssertEqual(m.counterparty, "APPLE.COM")
        XCTAssertEqual(m.declineReason, "الرصيد غير كافٍ")
        XCTAssertEqual(m.date, date(2026, 11, 20, 21, 5))
    }

    func testSecurityNoticeIsIgnored() {
        XCTAssertNil(parser.parse("اشعار:تم تسجيل جهاز جديد للدخول لتطبيق الراجحي باستخدام البصمة"))
    }

    func testArabicDigitsDirectionMarksAndWindowsLineEndings() throws {
        let sms = "شراء PoS\r\n\u{200F}عبر:١٢٣٤;مدى-ابل باي\r\nبـSAR ٥٠\r\nلـPETROLY\r\n٢٣/١١/٢٦ ٠٠:٢٣"
        let m = try XCTUnwrap(parser.parse(sms))
        XCTAssertEqual(m.amount, Money(riyals: 50))
        XCTAssertEqual(m.card, "1234")
        XCTAssertEqual(m.counterparty, "PETROLY")
        XCTAssertEqual(m.date, date(2026, 11, 23, 0, 23))
    }

    func testReceivedTimeSettlesAmbiguousDate() throws {
        // If a purchase ever arrives with the transfer-style yy/MM/dd date,
        // the arrival time picks the right reading.
        let sms = "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR 10\nلـSOME SHOP\n26/11/21 10:00"
        let received = date(2026, 11, 21, 10, 1)
        let m = try XCTUnwrap(parser.parse(sms, receivedAt: received))
        XCTAssertEqual(m.date, date(2026, 11, 21, 10, 0))
    }

    func testMessageWithoutDateUsesReceivedTime() throws {
        let received = date(2026, 12, 1, 9, 0)
        let m = try XCTUnwrap(parser.parse("شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR 10\nلـSHOP", receivedAt: received))
        XCTAssertEqual(m.date, received)
    }
}
