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

/// Persistent, user-imported originals. Never follows or reconciles a Photos album.
public actor ImportedLibrary {
    public let store: LibraryStore
    public init(store: LibraryStore) { self.store = store }
    public func add(file: URL) async throws -> ImportResult {
        let lease = try await store.acquireLease()
        defer { withExtendedLifetime(lease) {} }
        var index = try await store.read().index
        let staging = store.gifsDirectory.appendingPathComponent(".import-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: file, to: staging)
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let source = CGImageSourceCreateWithURL(staging as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String), type.conforms(to: .image),
              let ext = type.preferredFilenameExtension,
              LibraryIndex.isSafeMediaName("image.\(ext)") else { throw ImportError.unsupportedImage }
        // Force one small decode to reject unreadable/corrupt originals without decoding full frames.
        guard CGImageSourceCreateThumbnailAtIndex(source, 0,
            [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 32] as CFDictionary) != nil else {
            throw ImportError.unsupportedImage
        }
        let handle = try FileHandle(forReadingFrom: staging)
        defer { try? handle.close() }
        var hash = SHA256(); var size: Int64 = 0
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            try Task.checkCancellation(); hash.update(data: chunk); size += Int64(chunk.count)
        }
        let id = "import-" + hash.finalize().map { String(format: "%02x", $0) }.joined()
        if let old = index.records.first(where: { $0.id == id }), let name = old.cachedFilename,
           await store.fileExists(name) { return ImportResult(index: index, added: false) }
        let filename = UUID().uuidString + "." + ext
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
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let original = file.lastPathComponent
            let metadata = AssetMetadata(id: id, originalFilename: original, creationDate: Date(),
                resourceUTI: type.identifier, pixelWidth: properties?[kCGImagePropertyPixelWidth] as? Int ?? 0,
                pixelHeight: properties?[kCGImagePropertyPixelHeight] as? Int ?? 0)
            index.album = AlbumSelection(id: "manual.library", name: "My Library")
            index.records.removeAll { $0.id == id }
            index.records.append(GIFRecord(metadata: metadata, cachedFilename: filename, byteSize: size, availability: .cached))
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
        var index = try await store.read().index
        index.records.removeAll { $0.id == id }
        try await store.commit(index, lease: lease)
        try await store.prune(keeping: Set(index.records.compactMap(\.cachedFilename)), lease: lease)
        return index
    }
}
