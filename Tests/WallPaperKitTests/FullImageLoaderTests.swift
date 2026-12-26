import Testing
import Foundation
import AppKit
@testable import WallPaperKit

/// The window-filling preview must show the original image, but still decode it
/// at a bounded size so large files do not exhaust memory.
@Suite("Full-resolution preview loading")
struct FullImageLoaderTests {
    @Test("decode target follows the window size in backing pixels")
    func decodeTargetScales() {
        // 1400x900 pt window at 2x -> longest edge 2800 px
        #expect(FullImageLoader.decodeTarget(forViewSize: CGSize(width: 1400, height: 900), scale: 2) == 2800)
    }

    @Test("decode target is clamped to a sane range")
    func decodeTargetClamped() {
        // Tiny window must still decode at least 800 px so it is not blurry.
        #expect(FullImageLoader.decodeTarget(forViewSize: CGSize(width: 100, height: 80), scale: 1) == 800)
        // Enormous window must not decode beyond 4096 px.
        #expect(FullImageLoader.decodeTarget(forViewSize: CGSize(width: 5000, height: 3000), scale: 2) == 4096)
        // A zero/unknown size must not produce 0 or a negative target.
        #expect(FullImageLoader.decodeTarget(forViewSize: .zero, scale: 2) >= 800)
    }

    @Test("a real JPEG decodes and keeps its aspect ratio")
    func decodesJPEG() throws {
        let (url, cleanup) = try makeJPEG(width: 600, height: 900)
        defer { cleanup() }

        let loaded = try #require(FullImageLoader.decode(fileAt: url, maxPixelSize: 450))
        // Longest edge is clamped to the requested target…
        #expect(max(loaded.pixelWidth, loaded.pixelHeight) <= 450)
        // …and the portrait aspect ratio is preserved.
        #expect(loaded.pixelHeight > loaded.pixelWidth)
        let ratio = Double(loaded.pixelWidth) / Double(loaded.pixelHeight)
        #expect(abs(ratio - 600.0 / 900.0) < 0.05)
    }

    @Test("decoding at full size keeps the original dimensions")
    func decodesAtFullSize() throws {
        let (url, cleanup) = try makeJPEG(width: 640, height: 480)
        defer { cleanup() }

        let loaded = try #require(FullImageLoader.decode(fileAt: url, maxPixelSize: 4096))
        #expect(loaded.pixelWidth == 640)
        #expect(loaded.pixelHeight == 480)
    }

    @Test("corrupt data is rejected rather than producing a broken image")
    func rejectsCorruptData() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-corrupt-\(UUID().uuidString).jpg")
        try Data("not an image".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(FullImageLoader.decode(fileAt: url, maxPixelSize: 800) == nil)
    }

    @Test("missing file returns nil")
    func missingFile() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-missing-\(UUID().uuidString).jpg")
        #expect(FullImageLoader.decode(fileAt: url, maxPixelSize: 800) == nil)
    }

    // MARK: Helper

    /// Writes a solid-colour JPEG of the given size and returns its URL.
    private func makeJPEG(width: Int, height: Int) throws -> (URL, () -> Void) {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()

        let data = try #require(rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-test-\(UUID().uuidString).jpg")
        try data.write(to: url)
        return (url, { try? FileManager.default.removeItem(at: url) })
    }
}
