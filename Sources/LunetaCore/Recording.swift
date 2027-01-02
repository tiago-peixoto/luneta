import Compression
import CoreGraphics
import Foundation
import ImageIO

public struct Recording: Sendable, Equatable {
    public struct Frame: Sendable, Equatable {
        public let url: URL
        public let tenths: Int

        public var time: String { Recording.time(tenths) }
    }

    public let frames: [Frame]
    public let sheets: [URL]
    public let video: URL
    public let durationTenths: Int
    public let size: Annotation.ImageSize

    static func time(_ tenths: Int) -> String {
        "\(tenths / 10).\(tenths % 10) s"
    }

    var files: [URL] { sheets + frames.map(\.url) + [video] }

    func copyingFiles(_ copy: (URL, String) throws -> URL) rethrows -> Recording {
        let images = try sheets.enumerated().map { index, url in
            try copy(url, index == 0 ? ".png" : "-sheet-\(index + 1).png")
        }
        let copies = try frames.enumerated().map { index, frame in
            Frame(url: try copy(frame.url, "-frame-\(index + 1).png"), tenths: frame.tenths)
        }
        return Recording(frames: copies, sheets: images, video: try copy(video, ".mp4"),
                         durationTenths: durationTenths, size: size)
    }
}

/// Only a draft transfers ownership of its files to Session.
public struct RecordingDraft: Sendable {
    public let recording: Recording

    fileprivate init(_ recording: Recording) {
        self.recording = recording
    }
}

/// Supply at most one pair per tenth of a second. The picture without the pointer must not be newer than the other,
/// or a change is kept with its old picture and the new picture counts as a repeat.
/// The caller owns the private temporary folder until the session saves the recording.
public final class RecordingFrames {
    public var frames: [Recording.Frame] { kept.map(\.frame) }
    public private(set) var repeats = 0
    public var videoURL: URL { folder.appendingPathComponent("recording.mp4") }
    private var kept: [(frame: Recording.Frame, pixels: NSData)] = []
    private let folder: URL
    private let size: Annotation.ImageSize
    private var previous: CGContext?
    private var lastSample = -1

    public init(folder: URL, size: Annotation.ImageSize) {
        self.folder = folder
        self.size = size
    }

    public func append(at tenths: Int, withoutCursor: CGImage, withCursor: CGImage) throws {
        guard tenths > lastSample, tenths < 150, size.pixelsPerPoint > 0,
              withoutCursor.width == size.width, withoutCursor.height == size.height,
              withCursor.width == size.width, withCursor.height == size.height else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let pixels = try bitmap(width: size.width, height: size.height)
        pixels.draw(withoutCursor, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        if let previous, !changed(previous, pixels) {
            repeats += 1
            lastSample = tenths
            return
        }

        guard let data = pixels.data else { throw CocoaError(.fileReadCorruptFile) }
        let compressed = try NSData(bytesNoCopy: data, length: pixels.bytesPerRow * size.height, freeWhenDone: false)
            .compressed(using: .lz4)
        let url = folder.appendingPathComponent("frame-\(tenths).png")
        try writePNG(withCursor, to: url)
        kept.append((.init(url: url, tenths: tenths), compressed))
        previous = pixels
        lastSample = tenths
        if kept.count > 24 {
            func span(_ i: Int) -> Int { kept[i + 1].frame.tenths - kept[i - 1].frame.tenths }
            if let index = (1..<(kept.count - 1)).min(by: { span($0) < span($1) }) {
                try removeFrame(at: index)
                if try !changed(unpack(kept[index - 1].pixels), unpack(kept[index].pixels)) {
                    try removeFrame(at: index == kept.count - 1 ? index - 1 : index)
                }
            }
        }
    }

    private func removeFrame(at index: Int) throws {
        try FileManager.default.removeItem(at: kept.remove(at: index).frame.url)
    }

    private func unpack(_ compressed: NSData) throws -> CGContext {
        let pixels = try bitmap(width: size.width, height: size.height)
        let length = pixels.bytesPerRow * size.height
        guard let data = pixels.data,
              compression_decode_buffer(data.assumingMemoryBound(to: UInt8.self), length,
                                        compressed.bytes.assumingMemoryBound(to: UInt8.self), compressed.length,
                                        nil, COMPRESSION_LZ4) == length else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return pixels
    }

    public func finish(durationTenths: Int) throws -> RecordingDraft {
        let frames = frames
        guard !frames.isEmpty, durationTenths >= lastSample, durationTenths <= 150 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var sheets: [URL] = []
        for start in stride(from: 0, to: frames.count, by: 6) {
            let url = folder.appendingPathComponent("sheet-\(sheets.count + 1).png")
            try writeSheet(frames[start...].prefix(6), size: size, to: url)
            sheets.append(url)
        }
        return RecordingDraft(Recording(frames: frames, sheets: sheets, video: videoURL,
                                        durationTenths: durationTenths, size: size))
    }

    // Measure the whole changed region, so two distant thin strokes still count as a change.
    private func changed(_ before: CGContext, _ after: CGContext) -> Bool {
        guard let a = before.data, let b = after.data else { return true }
        var left = size.width
        var right = -1
        var top: Int?
        for y in 0..<size.height {
            let old = a.advanced(by: y * before.bytesPerRow)
            let new = b.advanced(by: y * after.bytesPerRow)
            if memcmp(old, new, size.width * 4) == 0 { continue }
            let first = top ?? y
            top = first
            if Double(y - first + 1) > 40 * size.pixelsPerPoint { return true }
            for x in 0..<size.width where old.load(fromByteOffset: x * 4, as: UInt32.self)
                != new.load(fromByteOffset: x * 4, as: UInt32.self) {
                left = min(left, x)
                right = max(right, x)
                if Double(right - left + 1) > 3 * size.pixelsPerPoint { return true }
            }
        }
        return false
    }
}

func bitmap(width: Int, height: Int) throws -> CGContext {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return context
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}
