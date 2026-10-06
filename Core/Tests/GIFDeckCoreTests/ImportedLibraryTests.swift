import XCTest
import Foundation
import ImageIO
import GIFDeckCore

final class ImportedLibraryTests: XCTestCase, @unchecked Sendable {
    private let gif = Data(base64Encoded: "R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAQABAAAIBAABBAQAIfkEAAoAAAAsAAAAAAEAAQCBAAD/AAAAAAAAAAAACAQAAQQEADs=")!
    private func workspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
    func testImportPreservesAnimatedOriginalAndSurvivesReopeningWithoutSource() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("funny.gif"); try gif.write(to: original)
        let store = try LibraryStore(root: root.appendingPathComponent("private-library"))
        let result = try await ImportedLibrary(store: store).add(file: original)
        XCTAssertTrue(result.added)
        try FileManager.default.removeItem(at: original)
        let reopened = try LibraryStore(root: store.root)
        let index = try await reopened.read().index
        let name = try XCTUnwrap(index.records.first?.cachedFilename)
        let data = try Data(contentsOf: reopened.fileURL(name))
        XCTAssertEqual(data, gif)
        XCTAssertEqual(index.records.first?.metadata.originalFilename, "funny.gif")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
    }
    func testRepeatedBytesWithDifferentFilenamesAreDeduplicated() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("a.gif"), b = root.appendingPathComponent("b.gif")
        try gif.write(to: a); try gif.write(to: b)
        let store = try LibraryStore(root: root.appendingPathComponent("library"))
        let library = ImportedLibrary(store: store)
        _ = try await library.add(file: a)
        let result = try await library.add(file: b)
        XCTAssertFalse(result.added)
        XCTAssertEqual(result.index.records.count, 1)
        let names = try await store.cachedFilenames()
        XCTAssertEqual(names.count, 1)
    }
    func testInvalidImageDoesNotChangeExistingLibraryOrLeaveTemporaryFiles() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let valid = root.appendingPathComponent("a.gif"), bad = root.appendingPathComponent("fake.png")
        try gif.write(to: valid); try Data("not an image".utf8).write(to: bad)
        let store = try LibraryStore(root: root.appendingPathComponent("library")); let library = ImportedLibrary(store: store)
        let before = try await library.add(file: valid).index
        do { _ = try await library.add(file: bad); XCTFail("Expected invalid image rejection") }
        catch ImportError.unsupportedImage { }
        let after = try await store.read().index
        XCTAssertEqual(before, after)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.gifsDirectory.path).count, 1)
    }
    func testRemovingCopyDoesNotRemoveOriginal() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("a.gif"); try gif.write(to: original)
        let store = try LibraryStore(root: root.appendingPathComponent("library")); let library = ImportedLibrary(store: store)
        let imported = try await library.add(file: original)
        let id = try XCTUnwrap(imported.index.records.first?.id)
        let removed = try await library.remove(id: id)
        XCTAssertTrue(removed.records.isEmpty)
        let names = try await store.cachedFilenames(); XCTAssertTrue(names.isEmpty)
        XCTAssertEqual(try Data(contentsOf: original), gif)
    }
    func testStaticPNGIsPreservedWithCorrectFileType() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(CGImageSourceCreateWithData(gif as CFData, nil))
        let frame = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let original = root.appendingPathComponent("picture.png")
        let output = try XCTUnwrap(CGImageDestinationCreateWithURL(original as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, frame, nil); XCTAssertTrue(CGImageDestinationFinalize(output))
        let store = try LibraryStore(root: root.appendingPathComponent("library"))
        let result = try await ImportedLibrary(store: store).add(file: original)
        let record = try XCTUnwrap(result.index.records.first)
        XCTAssertEqual(record.metadata.resourceUTI, "public.png")
        let name = try XCTUnwrap(record.cachedFilename)
        XCTAssertTrue(name.hasSuffix(".png"))
        XCTAssertEqual(try Data(contentsOf: store.fileURL(name)), try Data(contentsOf: original))
    }
}
