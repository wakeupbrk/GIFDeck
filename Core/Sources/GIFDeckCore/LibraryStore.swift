import Foundation
import Darwin

public enum StorageError: LocalizedError, Sendable {
    case appGroupUnavailable, corruptIndex, unsupportedSchema, busy, invalidFilename, io(Int32)
    public var errorDescription: String? {
        switch self {
        case .appGroupUnavailable: "The shared library could not be opened. Both GIFDeck targets need the same provisioned App Group."
        case .corruptIndex: "The library index needs rebuilding. Open GIFDeck and sync again."
        case .unsupportedSchema: "This library was created by a newer GIFDeck version. Update both the app and Messages extension."
        case .busy: "The library is updating. Try again in a moment."
        case .invalidFilename: "The cached file name is invalid. Rebuild the library."
        case .io: "The local library could not be saved. Check available iPhone storage and try again."
        }
    }
}

/// flock spans both processes and stays held across suspension in the sync actor.
/// Nonblocking acquisition avoids blocking any executor while another process imports.
public final class LibraryLease: @unchecked Sendable {
    private let descriptor: Int32
    fileprivate init(url: URL) throws {
        descriptor = open(url.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw StorageError.io(errno) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor); throw StorageError.busy
        }
    }
    deinit { flock(descriptor, LOCK_UN); close(descriptor) }
}

public struct LibrarySnapshot: Sendable {
    public let index: LibraryIndex
    public let recoveredCorruption: Bool
}

public actor LibraryStore {
    public nonisolated let root: URL
    public nonisolated var gifsDirectory: URL { root.appendingPathComponent("GIFs", isDirectory: true) }
    private var indexURL: URL { root.appendingPathComponent("index.json") }
    private var selectionURL: URL { root.appendingPathComponent("selection.json") }
    public init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root.appendingPathComponent("GIFs"), withIntermediateDirectories: true)
        var localRoot = root
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try localRoot.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: root.path)
        #endif
    }
    public func acquireLease() throws -> LibraryLease { try LibraryLease(url: root.appendingPathComponent("library.lock")) }
    public func read() throws -> LibrarySnapshot {
        let selection: AlbumSelection?
        if FileManager.default.fileExists(atPath: selectionURL.path) {
            let data = try Data(contentsOf: selectionURL)
            do { selection = try JSONDecoder().decode(AlbumSelection?.self, from: data) }
            catch { throw StorageError.corruptIndex }
        } else { selection = nil }
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            return LibrarySnapshot(index: LibraryIndex(album: selection), recoveredCorruption: selection != nil)
        }
        // I/O errors (including a locked device) must never be mistaken for JSON corruption.
        let data = try Data(contentsOf: indexURL)
        do {
            let index = try JSONDecoder().decode(LibraryIndex.self, from: data)
            try index.validate()
            guard index.album?.id == selection?.id else {
                return LibrarySnapshot(index: LibraryIndex(album: selection), recoveredCorruption: true)
            }
            return LibrarySnapshot(index: index, recoveredCorruption: false)
        } catch StorageError.unsupportedSchema { throw StorageError.unsupportedSchema }
        catch { return LibrarySnapshot(index: LibraryIndex(album: selection), recoveredCorruption: true) }
    }
    /// Caller must retain a LibraryLease throughout every mutation transaction.
    public func select(_ album: AlbumSelection?, lease: LibraryLease, notice: String? = nil,
                       retainingAssetIDs: Set<String> = []) throws {
        _ = lease
        let previous = try read().index
        let retained = album == nil ? [] : previous.records.filter { retainingAssetIDs.contains($0.id) }
        try atomicWrite(JSONEncoder().encode(album), to: selectionURL)
        try commit(LibraryIndex(album: album, records: retained, notice: notice), lease: lease)
        try prune(keeping: Set(retained.compactMap(\.cachedFilename)), lease: lease)
    }
    public func commit(_ index: LibraryIndex, lease: LibraryLease) throws {
        _ = lease; try index.validate()
        try atomicWrite(JSONEncoder().encode(index), to: indexURL)
        // Maintain a separate recovery record, including an album rename.
        try atomicWrite(JSONEncoder().encode(index.album), to: selectionURL)
    }
    public func clear(lease: LibraryLease) throws {
        let index = try read().index
        try commit(LibraryIndex(album: index.album), lease: lease)
        try prune(keeping: [], lease: lease)
    }
    public nonisolated func fileURL(_ name: String) throws -> URL {
        guard LibraryIndex.isSafeMediaName(name) else { throw StorageError.invalidFilename }
        return gifsDirectory.appendingPathComponent(name)
    }
    public func fileExists(_ name: String) -> Bool {
        guard let url = try? fileURL(name) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }
    public func cachedFilenames() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(at: gifsDirectory, includingPropertiesForKeys: nil)
            .filter { LibraryIndex.isSafeMediaName($0.lastPathComponent) }.map(\.lastPathComponent))
    }
    public func prune(keeping names: Set<String>, lease: LibraryLease) throws {
        _ = lease
        for url in try FileManager.default.contentsOfDirectory(at: gifsDirectory, includingPropertiesForKeys: nil) {
            if !names.contains(url.lastPathComponent) { try FileManager.default.removeItem(at: url) }
        }
    }
    /// Deletes these files, plus partial copies left by an interrupted import. Anything else stays.
    public func delete(_ names: [String], lease: LibraryLease) throws {
        _ = lease
        let names = Set(names)
        for url in try FileManager.default.contentsOfDirectory(at: gifsDirectory, includingPropertiesForKeys: nil)
        where names.contains(url.lastPathComponent) || url.lastPathComponent.hasPrefix(".import-") {
            try FileManager.default.removeItem(at: url)
        }
    }
    private func atomicWrite(_ data: Data, to destination: URL) throws {
        let temp = root.appendingPathComponent(".write-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        try data.write(to: temp, options: .withoutOverwriting)
        let handle = try FileHandle(forWritingTo: temp)
        do { try handle.synchronize(); try handle.close() }
        catch { try? handle.close(); throw error }
        guard rename(temp.path, destination.path) == 0 else { throw StorageError.io(errno) }
        // Persist the directory entry as well as the file before publishing completion.
        let fd = open(root.path, O_RDONLY)
        if fd >= 0 { _ = fsync(fd); close(fd) }
    }
}
