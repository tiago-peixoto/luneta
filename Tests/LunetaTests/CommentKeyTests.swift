import AppKit
import Testing
@testable import Luneta

/// Drives the comment card with real key events through the window, as typing does.
/// The window sits far off every screen, so nothing appears in front of the person running the tests.
@MainActor
struct CommentKeyTests {
    private func overlay(onCommit: @escaping (String) -> Void) -> (NSWindow, MarqueeView) {
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 800, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let marquee = MarqueeView(number: 1, visibleBounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                                  onCommit: onCommit, onCancel: {})
        window.contentView = marquee
        return (window, marquee)
    }

    private func press(_ characters: String, keyCode: UInt16 = 0, in window: NSWindow) {
        window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, characters: characters,
                                          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!)
    }

    @Test func typingThenReturnSavesTheComment() {
        var saved: [String] = []
        let (window, marquee) = overlay { saved.append($0) }
        marquee.showComposer(for: CGRect(x: 100, y: 300, width: 200, height: 100))
        "Fix this".forEach { press(String($0), in: window) }
        press("\r", keyCode: 36, in: window)
        #expect(saved == ["Fix this"])
    }

    @Test func theNextSelectionGetsTheObservatoryCard() {
        let (window, marquee) = overlay { _ in }
        marquee.showComposer(for: CGRect(x: 100, y: 300, width: 200, height: 100))
        press("\r", keyCode: 36, in: window)
        marquee.reset()
        marquee.showComposer(for: CGRect(x: 120, y: 320, width: 200, height: 100))
        let composer = marquee.composer
        #expect(composer?.field.isBezeled == false)
        #expect(composer?.field.placeholderAttributedString?.string == "What should change here?")
        #expect(window.firstResponder === composer?.field.currentEditor())
    }

    @Test func clickingTheCardPaddingKeepsTheSelectionAndComment() {
        let (window, marquee) = overlay { _ in }
        let selection = CGRect(x: 100, y: 300, width: 200, height: 100)
        marquee.showComposer(for: selection)
        let composer = marquee.composer!
        "Fix".forEach { press(String($0), in: window) }
        let padding = composer.convert(CGPoint(x: 4, y: 4), to: nil)
        // Off-screen windows drop mouse events, so deliver them to the view the click hits, as the window would.
        let hit = marquee.hitTest(marquee.convert(padding, from: nil))!
        #expect(hit === composer)
        func click(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: padding, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        hit.mouseDown(with: click(.leftMouseDown))
        hit.mouseUp(with: click(.leftMouseUp))
        #expect(marquee.selection == selection)
        #expect(marquee.composer === composer)
        #expect(marquee.subviews.count == 1)
        #expect(window.firstResponder === composer.field.currentEditor())
        press("s", in: window)
        #expect(composer.field.stringValue == "Fixs")
    }

    @Test func findsAnotherRunningCopyButNeverItself() {
        #expect(AppDelegate.otherCopy(of: "com.apple.finder") != nil)
        #expect(AppDelegate.otherCopy(of: "dev.luneta.not-installed") == nil)
        if let own = Bundle.main.bundleIdentifier {
            #expect(AppDelegate.otherCopy(of: own)?.processIdentifier != getpid())
        }
    }
}
