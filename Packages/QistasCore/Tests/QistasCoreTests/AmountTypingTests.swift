import XCTest
@testable import QistasCore

final class AmountTypingTests: XCTestCase {
    private func typed(_ keys: String) -> AmountTyping {
        var typing = AmountTyping()
        for key in keys {
            switch key {
            case ".": typing.point()
            case "<": typing.delete()
            default: typing.type(Int(String(key))!)
            }
        }
        return typing
    }

    func testTyping() {
        for (keys, shown, halalas) in [
            ("", "0", 0), ("250", "250", 25_000), ("1250", "1,250", 125_000), ("007", "7", 700), ("12.5", "12.5", 1_250),
            ("12.", "12.", 1_200), (".5", "0.5", 50), ("9.999", "9.99", 999), ("1.2.3", "1.23", 123), ("123456789", "1,234,567", 123_456_700),
            ("25<", "2", 200), ("2<<", "0", 0), ("0.<", "0", 0), ("12.5<<", "12", 1_200),
        ] {
            XCTAssertEqual(typed(keys).shown, shown, keys)
            XCTAssertEqual(typed(keys).amount, Money(halalas: halalas), keys)
        }
    }
}
