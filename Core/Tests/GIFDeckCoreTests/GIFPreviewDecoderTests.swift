import XCTest
import Foundation
import ImageIO
import CoreGraphics
import GIFDeckCore

final class GIFPreviewDecoderTests: XCTestCase, @unchecked Sendable {
    private func workspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeGIF(in root: URL) throws -> URL {
        let url = root.appendingPathComponent("animated.gif")
        let output = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, 2, nil))
        let context = try XCTUnwrap(CGContext(data: nil, width: 640, height: 320, bitsPerComponent: 8,
            bytesPerRow: 640 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for color in [CGColor(red: 1, green: 0, blue: 0, alpha: 1), CGColor(red: 0, green: 0, blue: 1, alpha: 1)] {
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 320))
            let image = try XCTUnwrap(context.makeImage())
            CGImageDestinationAddImage(output, image,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.08]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(output))
        return url
    }

    func testAll37IndependentPreviewsAdvanceAndLoopWithSmallFrames() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let url = try makeGIF(in: root)
        // Exercise the number of previews in the reported expanded library concurrently.
        let results = await withTaskGroup(of: [GIFPreviewFrame?].self) { group in
            for _ in 0..<37 {
                group.addTask {
                    let decoder = GIFPreviewDecoder(url: url)
                    let first = await decoder.frame(at: 0)
                    let second = await decoder.frame(at: first?.nextIndex ?? 0)
                    let loop = await decoder.frame(at: second?.nextIndex ?? 0)
                    return [first, second, loop]
                }
            }
            var results: [[GIFPreviewFrame?]] = []
            for await frames in group { results.append(frames) }
            return results
        }
        XCTAssertEqual(results.count, 37)
        for frames in results {
            let first = try XCTUnwrap(frames[0]), second = try XCTUnwrap(frames[1]), loop = try XCTUnwrap(frames[2])
            XCTAssertTrue(first.isAnimated)
            XCTAssertTrue(second.isAnimated)
            XCTAssertEqual(first.nextIndex, 1)
            XCTAssertEqual(second.nextIndex, 0)
            XCTAssertEqual(first.delay, 0.08, accuracy: 0.01)
            XCTAssertLessThanOrEqual(max(first.image.width, first.image.height), 180)
            let firstPixels = try XCTUnwrap(first.image.dataProvider?.data) as Data
            let secondPixels = try XCTUnwrap(second.image.dataProvider?.data) as Data
            let loopPixels = try XCTUnwrap(loop.image.dataProvider?.data) as Data
            XCTAssertNotEqual(firstPixels, secondPixels)
            XCTAssertEqual(firstPixels, loopPixels)
        }
    }

    func testSavedGIFStillAnimatesAfterReopeningWithoutOriginal() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let original = try makeGIF(in: root)
        let store = try LibraryStore(root: root.appendingPathComponent("library"))
        _ = try await ImportedLibrary(store: store).add(file: original)
        try FileManager.default.removeItem(at: original)
        let reopened = try LibraryStore(root: store.root)
        let index = try await reopened.read().index
        let name = try XCTUnwrap(index.records.first?.cachedFilename)
        let decoder = GIFPreviewDecoder(url: try reopened.fileURL(name))
        let firstResult = await decoder.frame(at: 0)
        let first = try XCTUnwrap(firstResult)
        let nextResult = await decoder.frame(at: first.nextIndex)
        let next = try XCTUnwrap(nextResult)
        XCTAssertTrue(first.isAnimated)
        XCTAssertTrue(next.isAnimated)
        XCTAssertNotEqual(first.image.dataProvider?.data as Data?, next.image.dataProvider?.data as Data?)
    }

    func testStaticImageDoesNotEnterAnimationLoop() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let gif = try makeGIF(in: root)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let png = root.appendingPathComponent("static.png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(png as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let decoder = GIFPreviewDecoder(url: png)
        let result = await decoder.frame(at: 0)
        let frame = try XCTUnwrap(result)
        XCTAssertFalse(frame.isAnimated)
        XCTAssertEqual(frame.nextIndex, 0)
    }
}
