import XCTest
import SwiftUI
import UIKit
import QistasCore
@testable import Qistas

/// A missing font or picture shows as nothing at all, so both are checked by name.
final class LookTests: XCTestCase {
    func testFontsAreInTheApp() {
        for weight in [.regular, .medium, .semibold, .bold] as [Font.Weight] {
            XCTAssertNotNil(UIFont(name: AppFont.name(weight), size: 12), AppFont.name(weight))
        }
    }

    func testEveryPictureExists() {
        let others = [
            "drop.fill", "bubble.left.and.text.bubble.right.fill", "slider.horizontal.3", "tag.fill", "nosign", "hand.tap.fill",
            "clock.arrow.circlepath", "calendar", "questionmark", "star.fill", "hourglass", "delete.left", "exclamationmark.circle.fill",
            "checkmark.circle.fill", "questionmark.circle.fill", "square.and.pencil", "tray.and.arrow.down.fill", "bag.fill", "arrow.uturn.backward",
            "umbrella.fill", "arrow.left.arrow.right", "arrow.forward", "chevron.forward",
        ]
        let answers = [TransactionKind.purchase, .incomingTransfer, .outgoingTransfer].flatMap { AnswerOption.options(for: $0) }.map(\.symbol)
        for name in Symbols.all + others + answers { XCTAssertNotNil(UIImage(systemName: name), name) }
        XCTAssertNotNil(UIImage(named: "jar"))
    }

    func testWordsFindTheirPicture() {
        for (word, symbol) in [
            ("النت", "wifi"), ("نت", "wifi"), ("بنت خالتي", "bag.fill"), ("السكن", "house.fill"), ("إيجار الشقة", "house.fill"),
            ("قسط الجوال", "iphone"), ("فاتورة الجوال", "phone.fill"), ("توصيل أكل", "takeoutbag.and.cup.and.straw.fill"), ("مطاعم", "fork.knife"), ("النادي", "dumbbell.fill"),
            ("شحن برق", "bolt.fill"), ("غسيل سيارة", "car.fill"), ("أقساط", "creditcard.fill"), ("شي غريب", "bag.fill"),
            ("أسنان", "cross.case.fill"), ("صدقة", "heart.fill"), ("تذاكر فلم", "ticket.fill"),
        ] {
            XCTAssertEqual(Symbols.symbol(word), symbol, word)
        }
    }
}
