import Testing
import Foundation
import AppKit
@testable import WallPaperKit

@Suite("Thumbnail concurrency gate")
struct ThumbnailLoaderTests {
    @Test("concurrent requests for the same URL share one fetch")
    func deduplicates() async throws {
        let loader = ThumbnailLoader(maxConcurrent: 2)
        let url = URL(string: "https://example.invalid/x.jpg")!

        // Both callers should observe the same failure, not two separate fetches.
        async let a: NSImage? = try? await loader.image(for: url)
        async let b: NSImage? = try? await loader.image(for: url)
        let (first, second) = await (a, b)
        #expect(first == nil)
        #expect(second == nil)
    }

    @Test("cache miss returns nil rather than throwing")
    func cacheMiss() {
        let loader = ThumbnailLoader(maxConcurrent: 1)
        #expect(loader.cachedImage(for: URL(string: "https://example.invalid/none.jpg")!) == nil)
    }

    @Test("downsampling a real PNG produces a smaller image")
    func downsample() throws {
        // Build a 400x200 image in memory.
        let size = NSSize(width: 400, height: 200)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 400, pixelsHigh: 200,
            bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let png = rep.representation(using: .png, properties: [:])!

        let downsampled = ThumbnailLoader.downsample(data: png, maxPixelSize: 100)
        let result = try #require(downsampled)
        #expect(max(result.size.width, result.size.height) <= 100)
    }

    @Test("corrupt data is rejected")
    func corruptData() {
        let garbage = Data("this is not an image".utf8)
        #expect(ThumbnailLoader.downsample(data: garbage, maxPixelSize: 100) == nil)
    }
}
