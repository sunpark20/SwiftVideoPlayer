import XCTest
import SwiftVideoPlayer
final class GestureTests: XCTestCase {
    func testBounds() {
        XCTAssertEqual(PlayerGestureMath.relativeSeek(from: 5, by: -10, duration: 30).target, 0)
        XCTAssertEqual(PlayerGestureMath.relativeSeek(from: 25, by: 10, duration: 30).appliedDelta, 5)
        XCTAssertEqual(PlayerGestureMath.dragRate(start: 1, translationHeight: -75), 2)
        XCTAssertEqual(PlayerGestureMath.scrubDelta(translation: 10, width: 0), 0)
    }
}
