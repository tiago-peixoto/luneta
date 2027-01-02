import CoreGraphics
import Testing
@testable import LunetaCore

struct WindowAttributionTests {
    private func window(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, layer: Int = 0, app: String, title: String? = nil) -> WindowAttribution.Window {
        WindowAttribution.Window(id: 1, pid: 1, bounds: CGRect(x: x, y: y, width: w, height: h), layer: layer, app: app, title: title)
    }

    @Test func frontWindowWinsWhereWindowsOverlap() {
        let marked = WindowAttribution.marked(by: CGRect(x: 100, y: 100, width: 200, height: 200), in: [
            window(0, 0, 1000, 1000, app: "Dia", title: "Front"),
            window(0, 0, 1000, 1000, app: "Finder", title: "Behind"),
        ])
        #expect(marked.map(\.title) == ["Front"])
    }

    @Test func dockAndMenuBarLayersAreIgnored() {
        let marked = WindowAttribution.marked(by: CGRect(x: 100, y: 100, width: 200, height: 200), in: [
            window(0, 0, 1000, 1000, layer: 20, app: "Dock"),
            window(0, 0, 1000, 1000, layer: 25, app: "Control Centre"),
            window(0, 0, 1000, 1000, layer: 3, app: "Luneta", title: "Luneta"),
        ])
        #expect(marked.map(\.app) == ["Luneta"])
    }

    @Test func twoHalvesGiveTwoWindowsFrontFirst() {
        let marked = WindowAttribution.marked(by: CGRect(x: 3503, y: -814, width: 300, height: 300), in: [
            window(3653, -1000, 800, 800, app: "Herdr", title: "herdr"),
            window(3000, -1000, 653, 800, app: "Luneta", title: "Luneta"),
        ])
        #expect(marked.map(\.app) == ["Herdr", "Luneta"])
    }

    @Test func windowsUnderAThirdAreLeftOut() {
        let marked = WindowAttribution.marked(by: CGRect(x: 0, y: 0, width: 300, height: 300), in: [
            window(0, 0, 90, 300, app: "Sliver", title: "a"),
            window(0, 0, 1000, 1000, app: "Main", title: "b"),
        ])
        #expect(marked.map(\.app) == ["Main"])
    }

    @Test func desktopGivesNoWindows() {
        let marked = WindowAttribution.marked(by: CGRect(x: 0, y: 0, width: 100, height: 100), in: [
            window(500, 500, 100, 100, app: "Elsewhere", title: "x"),
        ])
        #expect(marked.isEmpty)
    }
}
