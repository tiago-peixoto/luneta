import CoreText
import Foundation
import ImageIO

func writeSheet(_ frames: ArraySlice<Recording.Frame>, size: Annotation.ImageSize, to url: URL) throws {
    let columns = min(2, frames.count)
    let rows = (frames.count + 1) / 2
    let gap = 12
    let labelHeight = 40
    let maxWidth = (2576 - (columns + 1) * gap) / columns
    let maxHeight = (2576 - (rows + 1) * gap) / rows - labelHeight
    let scale = min(1, Double(maxWidth) / Double(size.width), Double(maxHeight) / Double(size.height))
    let width = max(1, Int(Double(size.width) * scale))
    let height = max(1, Int(Double(size.height) * scale))
    let cellWidth = max(100, width)
    let cellHeight = height + labelHeight
    let sheetWidth = columns * (cellWidth + gap) + gap
    let sheetHeight = rows * (cellHeight + gap) + gap
    let context = try bitmap(width: sheetWidth, height: sheetHeight)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
    context.interpolationQuality = .high
    let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
    for (index, frame) in frames.enumerated() {
        guard let source = CGImageSourceCreateWithURL(frame.url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let x = gap + index % columns * (cellWidth + gap)
        let y = sheetHeight - (index / columns + 1) * (cellHeight + gap)
        context.draw(image, in: CGRect(x: x + (cellWidth - width) / 2, y: y + labelHeight, width: width, height: height))
        let label = NSAttributedString(string: frame.time, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: x, y: y + 9)
        CTLineDraw(CTLineCreateWithAttributedString(label), context)
    }
    guard let sheet = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    try writePNG(sheet, to: url)
}
