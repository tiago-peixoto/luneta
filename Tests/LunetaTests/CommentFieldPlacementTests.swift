import CoreGraphics
import Testing
@testable import Luneta

@MainActor
struct CommentFieldPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func belowSelectionAndAtLeastMinimumWidth() {
        let frame = MarqueeView.commentFrame(beside: CGRect(x: 100, y: 300, width: 120, height: 100), in: screen, height: 22)
        #expect(frame == CGRect(x: 100, y: 270, width: 280, height: 22))
    }

    @Test func aboveWhenNoRoomBelow() {
        let frame = MarqueeView.commentFrame(beside: CGRect(x: 100, y: 10, width: 400, height: 100), in: screen, height: 22)
        #expect(frame == CGRect(x: 100, y: 118, width: 400, height: 22))
    }

    @Test func insideWhenSelectionFillsTheScreen() {
        let frame = MarqueeView.commentFrame(beside: screen, in: screen, height: 22)
        #expect(frame == CGRect(x: 8, y: 8, width: 984, height: 22))
    }

    @Test func keptInsideRightEdge() {
        let frame = MarqueeView.commentFrame(beside: CGRect(x: 900, y: 300, width: 50, height: 50), in: screen, height: 22)
        #expect(frame.maxX == 992)
        #expect(frame.width == 280)
    }
}
