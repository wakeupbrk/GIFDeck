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
    /// Distinct images: bytes after a GIF's trailer change its hash, not its picture.
    private func fill(_ library: ImportedLibrary, in root: URL, count: Int) async throws -> LibraryIndex {
        var index = LibraryIndex()
        for number in 0..<count {
            let file = root.appendingPathComponent("\(number).gif")
            try (gif + Data([UInt8(number)])).write(to: file)
            index = try await library.add(file: file).index
        }
        return index
    }
    func testAddingAndRemovingAfterIndexDamageKeepsEveryOtherImage() async throws {
        for damaged in ["index.json", "selection.json"] {
            let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
            let store = try LibraryStore(root: root.appendingPathComponent("library")); let library = ImportedLibrary(store: store)
            let before = try await fill(library, in: root, count: 5)
            try Data("{broken".utf8).write(to: store.root.appendingPathComponent(damaged))
            let extra = root.appendingPathComponent("extra.gif"); try (gif + Data([99])).write(to: extra)
            let added = try await library.add(file: extra).index
            XCTAssertEqual(added.records.count, 6, damaged)
            let removed = try await library.remove(id: XCTUnwrap(added.records.last?.id))
            XCTAssertEqual(Set(removed.records.map(\.id)), Set(before.records.map(\.id)), damaged)
            let names = try await store.cachedFilenames()
            XCTAssertEqual(names, Set(before.records.compactMap(\.cachedFilename)), damaged)
        }
    }
    func testLoadingRebuildsADamagedIndexOnce() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root.appendingPathComponent("library")); let library = ImportedLibrary(store: store)
        let before = try await fill(library, in: root, count: 3)
        try Data("{broken".utf8).write(to: store.root.appendingPathComponent("index.json"))
        let first = try await library.load(), second = try await library.load()
        XCTAssertTrue(first.repaired); XCTAssertFalse(second.repaired)
        XCTAssertEqual(first.index.records.map(\.id), before.records.map(\.id))
        XCTAssertEqual(first.index, second.index)
    }
    func testUnreadableAndUnlistedFilesSurviveRebuildAndRemoval() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root.appendingPathComponent("library")); let library = ImportedLibrary(store: store)
        _ = try await fill(library, in: root, count: 1)
        try Data("not an image".utf8).write(to: store.fileURL("mystery.gif"))
        try Data().write(to: store.gifsDirectory.appendingPathComponent(".import-stale"))
        try Data("{broken".utf8).write(to: store.root.appendingPathComponent("index.json"))
        let index = try await library.load().index
        XCTAssertEqual(index.records.count, 1)
        _ = try await library.remove(id: XCTUnwrap(index.records.first?.id))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.gifsDirectory.path), ["mystery.gif"])
    }
    func testNewerSchemaIsNeverRebuilt() async throws {
        let root = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root.appendingPathComponent("library")); let library = ImportedLibrary(store: store)
        var index = try await fill(library, in: root, count: 1); index.schemaVersion = 99
        let data = try JSONEncoder().encode(index), file = store.root.appendingPathComponent("index.json")
        try data.write(to: file)
        do { _ = try await library.load(); XCTFail("Newer library was rebuilt") } catch StorageError.unsupportedSchema { }
        XCTAssertEqual(try Data(contentsOf: file), data)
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
