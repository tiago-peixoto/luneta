import AppKit
import SwiftUI

/// The Observatory palette: each token is a dark and a light colour that follow the system appearance.
enum Palette {
    static let canvas = dynamic(dark: 0x0B1730, light: 0xEEF1F5)
    static let surface = dynamic(dark: 0x152540, light: 0xFAFCFF)
    static let ink = dynamic(dark: 0xF0EAD8, light: 0x17243B)
    static let muted = dynamic(dark: 0xA9B5CC, light: 0x58667C)
    static let border = dynamic(dark: 0x354866, light: 0xCDD6E4)
    static let brass = dynamic(dark: 0xD4BB85, light: 0x776037)
    static let wash = dynamic(dark: 0x273A57, light: 0xE4EAF4)

    private static func dynamic(dark: Int, light: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? rgb(dark) : rgb(light)
        }
    }

    static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    static let canvas = Color(nsColor: Palette.canvas)
    static let surface = Color(nsColor: Palette.surface)
    static let ink = Color(nsColor: Palette.ink)
    static let muted = Color(nsColor: Palette.muted)
    static let border = Color(nsColor: Palette.border)
    static let brass = Color(nsColor: Palette.brass)
    static let wash = Color(nsColor: Palette.wash)
}

extension Font {
    /// New York, the system serif, for headings: a modern echo of the Roman capitals in Sidereus Nuncius (1610).
    static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .serif) }
}

/// Four corner brackets around a ring, on a 24-point grid: the capture glyph on the Screen access page.
struct ViewfinderGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        for corner in [[(8, 3), (3, 3), (3, 8)], [(16, 3), (21, 3), (21, 8)], [(3, 16), (3, 21), (8, 21)], [(21, 16), (21, 21), (16, 21)]] {
            path.addLines(corner.map { p(CGFloat($0.0), CGFloat($0.1)) })
        }
        path.addEllipse(in: CGRect(origin: p(8.5, 8.5), size: CGSize(width: 7 * s, height: 7 * s)))
        return path
    }

    static func strokeStyle(size: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: 1.8 * size / 24, lineCap: .round)
    }
}

/// A 32-point control with its label and optional shortcut centred as one group.
/// A leading label read as a text field's placeholder, on Clear session and on a disabled Copy prompt.
struct PanelButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    var kind: Kind
    var shortcut: String?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label.font(.system(size: 12, weight: .semibold))
            if let shortcut {
                Text(shortcut).font(.system(size: 11)).accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .background(fill, in: .rect(cornerRadius: 8))
        .overlay {
            if kind == .secondary { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.border) }
        }
        .opacity(configuration.isPressed ? 0.8 : 1)
        .contentShape(.rect(cornerRadius: 8))
    }

    private var fill: Color {
        switch kind {
        case .primary: isEnabled ? .brass : .wash
        case .secondary: .canvas
        case .quiet: .surface
        }
    }

    private var ink: Color {
        switch kind {
        case .primary: isEnabled ? .canvas : .muted
        case .secondary: isEnabled ? .ink : .muted
        case .quiet: .muted
        }
    }
}

/// Three 2-point dots, the overflow mark used in the title bar and on each annotation row.
struct OverflowDots: View {
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2, height: 2) }
        }
        .foregroundStyle(Color.muted)
        .frame(width: 28, height: 28)
        .contentShape(.rect)
    }
}
