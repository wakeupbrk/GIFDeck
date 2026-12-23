import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

public enum ImportError: LocalizedError, Sendable {
    case unsupportedImage, missingImage
    public var errorDescription: String? {
        switch self {
        case .unsupportedImage: "This file isn’t a supported image. Choose a GIF, JPEG, PNG, HEIC, WebP, AVIF, or TIFF."
        case .missingImage: "The selected image couldn’t be opened. Try choosing it from Files."
        }
    }
}

public struct ImportResult: Sendable {
    public let index: LibraryIndex
    public let added: Bool
}

public struct LoadResult: Sendable {
    public let index: LibraryIndex
    /// The index was damaged and has been rebuilt from the saved files.
    public let repaired: Bool
}

/// Persistent, user-imported originals. Never follows or reconciles a Photos album.
public actor ImportedLibrary {
    public let store: LibraryStore
    public init(store: LibraryStore) { self.store = store }
    /// Reads the library, rebuilding a damaged index from the saved files first.
    public func load() async throws -> LoadResult {
        if let snapshot = try await intactSnapshot() { return LoadResult(index: snapshot.index, repaired: false) }
        let lease = try await store.acquireLease()
        defer { withExtendedLifetime(lease) {} }
        // Another process may have repaired it while this one waited for the lease.
        if let snapshot = try await intactSnapshot() { return LoadResult(index: snapshot.index, repaired: false) }
        return LoadResult(index: try await rebuild(lease: lease), repaired: true)
    }
    public func add(file: URL) async throws -> ImportResult {
        let lease = try await store.acquireLease()
        defer { withExtendedLifetime(lease) {} }
        var index = try await usableIndex(lease: lease)
        let staging = store.gifsDirectory.appendingPathComponent(".import-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: file, to: staging)
        defer { try? FileManager.default.removeItem(at: staging) }
        let media = try Self.inspect(staging)
        let id = media.id
        if let old = index.records.first(where: { $0.id == id }), let name = old.cachedFilename,
           await store.fileExists(name) { return ImportResult(index: index, added: false) }
        let filename = UUID().uuidString + "." + media.fileExtension
        let destination = try store.fileURL(filename)
        do {
            try Task.checkCancellation()
            try FileManager.default.moveItem(at: staging, to: destination)
            let output = try FileHandle(forWritingTo: destination)
            do { try output.synchronize(); try output.close() }
            catch { try? output.close(); throw error }
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: destination.path)
            #endif
            index.album = Self.album
            index.records.removeAll { $0.id == id }
            index.records.append(media.record(originalFilename: file.lastPathComponent, savedAs: filename, date: Date()))
            try await store.commit(index, lease: lease)
        } catch {
            // If the index committed before a recovery-record error, preserve its referenced file.
            if (try? await store.read().index.records.contains(where: { $0.cachedFilename == filename })) != true {
                try? FileManager.default.removeItem(at: destination)
            }
            throw error
        }
        return ImportResult(index: index, added: true)
    }
    public func remove(id: String) async throws -> LibraryIndex {
        let lease = try await store.acquireLease()
        defer { withExtendedLifetime(lease) {} }
        var index = try await usableIndex(lease: lease)
        let removed = index.records.filter { $0.id == id }.compactMap(\.cachedFilename)
        index.records.removeAll { $0.id == id }
        try await store.commit(index, lease: lease)
        // Only this image. A file the index doesn't know may be the last copy of something.
        try await store.delete(removed, lease: lease)
        return index
    }

    // MARK: Damaged index

    private static let album = AlbumSelection(id: "manual.library", name: "My Library")

    /// Nil when the index is damaged. I/O errors and newer schemas still throw: neither is damage.
    private func intactSnapshot() async throws -> LibrarySnapshot? {
        do {
            let snapshot = try await store.read()
            return snapshot.recoveredCorruption ? nil : snapshot
        } catch StorageError.corruptIndex { return nil }
    }
    private func usableIndex(lease: LibraryLease) async throws -> LibraryIndex {
        if let snapshot = try await intactSnapshot() { return snapshot.index }
        return try await rebuild(lease: lease)
    }
    /// Lists every saved image again. Files that no longer decode are left on disk, unlisted.
    private func rebuild(lease: LibraryLease) async throws -> LibraryIndex {
        var found: [(date: Date, record: GIFRecord)] = []
        for name in try await store.cachedFilenames() {
            let url = try store.fileURL(name)
            let media: Media
            do { media = try Self.inspect(url) } catch ImportError.unsupportedImage { continue }
            let date = try url.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast
            // The name it was imported under was only in the index.
            found.append((date, media.record(originalFilename: name, savedAs: name, date: date)))
        }
        found.sort { ($0.date, $0.record.id) < ($1.date, $1.record.id) }
        var seen = Set<String>()
        let index = LibraryIndex(album: Self.album, records: found.map(\.record).filter { seen.insert($0.id).inserted })
        try await store.commit(index, lease: lease)
        return index
    }

    private struct Media {
        let id: String, type: UTType, fileExtension: String, size: Int64, width: Int, height: Int
        func record(originalFilename: String, savedAs filename: String, date: Date) -> GIFRecord {
            GIFRecord(metadata: AssetMetadata(id: id, originalFilename: originalFilename, creationDate: date,
                                              resourceUTI: type.identifier, pixelWidth: width, pixelHeight: height),
                      cachedFilename: filename, byteSize: size, availability: .cached)
        }
    }
    private static func inspect(_ url: URL) throws -> Media {
        // Hash first, so a file that can't be read throws its I/O error instead of looking unsupported.
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256(); var size: Int64 = 0
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            try Task.checkCancellation(); hash.update(data: chunk); size += Int64(chunk.count)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String), type.conforms(to: .image),
              let ext = type.preferredFilenameExtension,
              LibraryIndex.isSafeMediaName("image.\(ext)") else { throw ImportError.unsupportedImage }
        // Force one small decode to reject unreadable/corrupt originals without decoding full frames.
        guard CGImageSourceCreateThumbnailAtIndex(source, 0,
            [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 32] as CFDictionary) != nil else {
            throw ImportError.unsupportedImage
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return Media(id: "import-" + hash.finalize().map { String(format: "%02x", $0) }.joined(), type: type,
                     fileExtension: ext, size: size, width: properties?[kCGImagePropertyPixelWidth] as? Int ?? 0,
                     height: properties?[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }
}
