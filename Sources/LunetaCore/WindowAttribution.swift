import CoreGraphics

/// Decides which windows a marquee shows, from the window server's on-screen list.
public enum WindowAttribution {
    /// One entry of the window list, in its coordinates: origin at the top-left of the main display.
    public struct Window: Sendable {
        public let id: CGWindowID
        public let pid: pid_t
        public let bounds: CGRect
        public let layer: Int
        public let app: String
        public let title: String?

        public init(id: CGWindowID, pid: pid_t, bounds: CGRect, layer: Int, app: String, title: String?) {
            self.id = id
            self.pid = pid
            self.bounds = bounds
            self.layer = layer
            self.app = app
            self.title = title
        }
    }

    /// The windows that cover at least a third of `rect`, largest share first.
    /// `windows` must be ordered front to back. A point belongs to the first ordinary window that contains it.
    public static func marked(by rect: CGRect, in windows: [Window]) -> [Window] {
        // The Dock (layer 20) and menu bar items (layer 25) cover the whole screen, and say nothing about the region.
        let ordinary = windows.filter { (0...8).contains($0.layer) }
        let grid = 24
        var hits = [Int](repeating: 0, count: ordinary.count)
        for row in 0..<grid {
            for column in 0..<grid {
                let point = CGPoint(x: rect.minX + rect.width * (CGFloat(column) + 0.5) / CGFloat(grid),
                                    y: rect.minY + rect.height * (CGFloat(row) + 0.5) / CGFloat(grid))
                if let index = ordinary.firstIndex(where: { $0.bounds.contains(point) }) { hits[index] += 1 }
            }
        }
        return hits.indices
            .filter { hits[$0] * 3 >= grid * grid }
            .sorted { hits[$0] != hits[$1] ? hits[$0] > hits[$1] : $0 < $1 }
            .map { ordinary[$0] }
    }
}
