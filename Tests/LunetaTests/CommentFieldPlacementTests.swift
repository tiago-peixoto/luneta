import CoreGraphics
import Testing
@testable import Luneta

@MainActor
struct CommentFieldPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = CGSize(width: 320, height: 120)

    @Test func sixteenPointsBelowSelectionAndAtLeastMinimumWidth() {
        let frame = MarqueeView.composerFrame(beside: CGRect(x: 100, y: 300, width: 120, height: 100), in: screen, size: size)
        #expect(frame == CGRect(x: 100, y: 164, width: 320, height: 120))
    }

    @Test func asWideAsAWideSelection() {
        let frame = MarqueeView.composerFrame(beside: CGRect(x: 100, y: 300, width: 400, height: 100), in: screen, size: size)
        #expect(frame.width == 400)
    }

    @Test func aboveAndClearOfTheBadgeWhenNoRoomBelow() {
        let frame = MarqueeView.composerFrame(beside: CGRect(x: 100, y: 10, width: 400, height: 100), in: screen, size: size)
        #expect(frame == CGRect(x: 100, y: 146, width: 400, height: 120))
    }

    @Test func atTheBottomWhenSelectionFillsTheScreen() {
        let frame = MarqueeView.composerFrame(beside: screen, in: screen, size: size)
        #expect(frame == CGRect(x: 16, y: 16, width: 968, height: 120))
    }

    @Test func keptInsideRightEdge() {
        let frame = MarqueeView.composerFrame(beside: CGRect(x: 900, y: 300, width: 50, height: 50), in: screen, size: size)
        #expect(frame.maxX == 984)
        #expect(frame.width == 320)
    }

    @Test func keptInsideLeftEdgeOfAScreenNotAtTheOrigin() {
        let second = CGRect(x: 1000, y: 0, width: 800, height: 600)
        let frame = MarqueeView.composerFrame(beside: CGRect(x: 1000, y: 300, width: 50, height: 50), in: second, size: size)
        #expect(frame.minX == 1016)
    }

    @Test func badgeAboveTheSelectionOrInsideAtTheTopEdge() {
        #expect(MarqueeView.badgeFrame(for: CGRect(x: 10, y: 100, width: 50, height: 50), in: screen)
            == CGRect(x: 10, y: 150, width: 24, height: 20))
        #expect(MarqueeView.badgeFrame(for: CGRect(x: 10, y: 700, width: 50, height: 100), in: screen)
            == CGRect(x: 10, y: 780, width: 24, height: 20))
    }
}
