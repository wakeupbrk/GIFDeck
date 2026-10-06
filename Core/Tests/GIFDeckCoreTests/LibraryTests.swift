import Foundation
import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import GIFDeckCore

final class LibraryTests: XCTestCase, @unchecked Sendable {
    func testGIFDetection() {
        XCTAssertTrue(GIFDetection.isGIF(uti: "com.compuserve.gif", filename: "reaction"))
        XCTAssertTrue(GIFDetection.isGIF(uti: "public.data", filename: "REACTION.GIF"))
        XCTAssertFalse(GIFDetection.isGIF(uti: "public.jpeg", filename: "cat.jpg"))
        XCTAssertFalse(GIFDetection.isGIF(uti: "public.png", filename: "cat.gif.png"))
        XCTAssertTrue(GIFDetection.hasGIFSignature(Data("GIF89a".utf8)))
        XCTAssertTrue(GIFDetection.hasGIFSignature(Data("GIF87a".utf8)))
        XCTAssertFalse(GIFDetection.hasGIFSignature(Data("JPEG00".utf8)))
    }
    func testIndexRoundTrip() throws {
        let index = LibraryIndex(album: .init(id: "album", name: "Reactions"), records: [
            .init(metadata: .init(id: "1", originalFilename: "smile.gif", modificationDate: Date(timeIntervalSince1970: 42)),
                  cachedFilename: "abc.gif", byteSize: 2048, availability: .cached)
        ], lastCompletedSync: Date(timeIntervalSince1970: 50))
        XCTAssertEqual(try JSONDecoder().decode(LibraryIndex.self, from: JSONEncoder().encode(index)), index)
        try index.validate()
    }
    func testReconciliationPreventsDuplicatesAndRemovesStale() {
        let one = AssetMetadata(id: "one", originalFilename: "one.gif")
        let two = AssetMetadata(id: "two", originalFilename: "two.gif")
        let old = [GIFRecord(metadata: one, cachedFilename: "one.gif", availability: .cached),
                   GIFRecord(metadata: two, cachedFilename: "two.gif", availability: .cached)]
        let plan = ReconciliationPlan(existing: old, assets: [one, one], fileExists: { _ in true })
        XCTAssertEqual(plan.unchanged.count, 1)
        XCTAssertTrue(plan.toImport.isEmpty)
        XCTAssertEqual(plan.removed.map(\.id), ["two"])
    }
    func testChangedMissingAndUnavailableAssetsAreRetried() {
        let original = AssetMetadata(id: "1", originalFilename: "1.gif")
        var changed = original; changed.modificationDate = Date()
        let record = GIFRecord(metadata: original, cachedFilename: "1.gif", availability: .cached)
        XCTAssertEqual(ReconciliationPlan(existing: [record], assets: [changed], fileExists: { _ in true }).toImport, [changed])
        XCTAssertEqual(ReconciliationPlan(existing: [record], assets: [original], fileExists: { _ in false }).toImport, [original])
        XCTAssertEqual(ReconciliationPlan(existing: [.init(metadata: original)], assets: [original], fileExists: { _ in true }).toImport, [original])
    }
    func testUnsafePathsAndDuplicateIDsRejected() {
        let meta = AssetMetadata(id: "1", originalFilename: "a.gif")
        for file in ["../a.gif", "/a.gif", "a/b.gif", ".a.gif", "a.mov", "a\\b.gif"] {
            XCTAssertThrowsError(try LibraryIndex(album: .init(id: "a", name: "A"), records: [.init(metadata: meta, cachedFilename: file)]).validate())
        }
        XCTAssertThrowsError(try LibraryIndex(album: .init(id: "a", name: "A"), records: [.init(metadata: meta), .init(metadata: meta)]).validate())
    }
    func testCorruptIndexRecoversAlbumWithoutLosingSelection() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root)
        let lease = try await store.acquireLease()
        try await store.select(.init(id: "photos-album", name: "GIFs"), lease: lease)
        try Data("broken json".utf8).write(to: root.appendingPathComponent("index.json"))
        let snapshot = try await store.read()
        XCTAssertTrue(snapshot.recoveredCorruption)
        XCTAssertEqual(snapshot.index.album?.id, "photos-album")
        XCTAssertTrue(snapshot.index.records.isEmpty)
        try await store.commit(snapshot.index, lease: lease)
        let repaired = try await store.read()
        XCTAssertFalse(repaired.recoveredCorruption)
    }
    func testPruneRemovesStaleFilesAndPartialImports() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root); let lease = try await store.acquireLease()
        for name in ["keep.gif", "stale.gif", "interrupted.partial"] {
            try Data("GIF89a".utf8).write(to: store.gifsDirectory.appendingPathComponent(name))
        }
        try await store.prune(keeping: ["keep.gif"], lease: lease)
        let files = try await store.cachedFilenames()
        XCTAssertEqual(files, ["keep.gif"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.gifsDirectory.appendingPathComponent("interrupted.partial").path))
    }
    func testCrossProcessLockExcludesConcurrentWriters() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let first = try LibraryStore(root: root); let second = try LibraryStore(root: root)
        let lease = try await first.acquireLease()
        do { _ = try await second.acquireLease(); XCTFail("Concurrent writer admitted") }
        catch StorageError.busy { }
        withExtendedLifetime(lease) {}
    }
    func testSelectionSurvivesRestartAndCacheClear() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let first = try LibraryStore(root: root); let lease = try await first.acquireLease()
        try await first.select(.init(id: "a", name: "GIFs"), lease: lease)
        try await first.clear(lease: lease)
        let reopened = try LibraryStore(root: root)
        let index = try await reopened.read().index
        XCTAssertEqual(index.album?.id, "a"); XCTAssertNil(index.lastCompletedSync)
        try await first.select(nil, lease: lease, notice: "That Photos album no longer exists.")
        let deleted = try await reopened.read().index
        XCTAssertNil(deleted.album); XCTAssertEqual(deleted.notice, "That Photos album no longer exists.")
    }
    func testFiveHundredUnchangedAssetsRequireNoImports() {
        let assets = (0..<550).map { AssetMetadata(id: "\($0)", originalFilename: "\($0).gif") }
        let records = assets.map { GIFRecord(metadata: $0, cachedFilename: "\($0.id).gif", availability: .cached) }
        let plan = ReconciliationPlan(existing: records, assets: assets, fileExists: { _ in true })
        XCTAssertEqual(plan.unchanged.count, 550); XCTAssertTrue(plan.toImport.isEmpty)
    }
    func testOriginalAnimatedGIFDataIsPreservedInCache() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root); let lease = try await store.acquireLease()
        let album = AlbumSelection(id: "album", name: "GIFs")
        try await store.select(album, lease: lease)
        let data = try XCTUnwrap(Data(base64Encoded: "R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAQABAAAIBAABBAQAIfkEAAoAAAAsAAAAAAEAAQCBAAD/AAAAAAAAAAAACAQAAQQEADs="))
        let url = try store.fileURL("original.gif")
        try data.write(to: url)
        let metadata = AssetMetadata(id: "photos-asset", originalFilename: "original.gif")
        try await store.commit(LibraryIndex(album: album, records: [
            .init(metadata: metadata, cachedFilename: "original.gif", byteSize: Int64(data.count), availability: .cached)
        ]), lease: lease)
        let stored = try Data(contentsOf: url)
        XCTAssertEqual(stored, data)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(stored as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.gif.identifier)
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 1, nil))
    }
    func testReadersNeverSeePartialIndexDuringWrites() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let writer = try LibraryStore(root: root); let reader = try LibraryStore(root: root)
        let lease = try await writer.acquireLease()
        let album = AlbumSelection(id: "a", name: "GIFs")
        try await writer.select(album, lease: lease)
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for n in 0..<60 {
                    try await writer.commit(LibraryIndex(album: album, records: [.init(metadata: .init(id: "\(n)", originalFilename: "test.gif"))]), lease: lease)
                }
            }
            group.addTask {
                for _ in 0..<150 {
                    let snapshot = try await reader.read()
                    XCTAssertFalse(snapshot.recoveredCorruption)
                    try snapshot.index.validate()
                    XCTAssertEqual(snapshot.index.album, album)
                }
            }
            try await group.waitForAll()
        }
    }
    func testNewerSchemaIsNotSilentlyOverwritten() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root); let lease = try await store.acquireLease()
        try await store.select(.init(id: "a", name: "A"), lease: lease)
        var index = LibraryIndex(album: .init(id: "a", name: "A")); index.schemaVersion = 2
        let bytes = try JSONEncoder().encode(index)
        try bytes.write(to: root.appendingPathComponent("index.json"))
        do { _ = try await store.read(); XCTFail("Future schema treated as corruption") }
        catch StorageError.unsupportedSchema { }
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("index.json")), bytes)
    }
    func testChangingAlbumReusesOverlappingAssets() async throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = try LibraryStore(root: root); let lease = try await store.acquireLease()
        let old = AlbumSelection(id: "old", name: "Old")
        try await store.select(old, lease: lease)
        let one = AssetMetadata(id: "one", originalFilename: "one.gif")
        let two = AssetMetadata(id: "two", originalFilename: "two.gif")
        for filename in ["one.gif", "two.gif"] { try Data("GIF89a".utf8).write(to: store.fileURL(filename)) }
        try await store.commit(LibraryIndex(album: old, records: [
            .init(metadata: one, cachedFilename: "one.gif", availability: .cached),
            .init(metadata: two, cachedFilename: "two.gif", availability: .cached)
        ]), lease: lease)
        try await store.select(.init(id: "new", name: "New"), lease: lease, retainingAssetIDs: ["one"])
        let index = try await store.read().index
        let files = try await store.cachedFilenames()
        XCTAssertEqual(index.records.map(\.id), ["one"])
        XCTAssertEqual(files, ["one.gif"])
        let plan = ReconciliationPlan(existing: index.records, assets: [one], fileExists: { files.contains($0) })
        XCTAssertTrue(plan.toImport.isEmpty)
        XCTAssertEqual(plan.unchanged.first?.cachedFilename, "one.gif")
    }
    private func temporaryRoot() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
}
