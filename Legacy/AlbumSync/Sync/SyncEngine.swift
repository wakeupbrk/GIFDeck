import Foundation
import ImageIO
import UniformTypeIdentifiers
import GIFDeckCore
@preconcurrency import Photos

struct SyncProgress: Sendable {
    let completed: Int
    let total: Int
}

actor SyncEngine {
    private let store: LibraryStore
    private let photos = PhotosService()
    private var running = false
    init(store: LibraryStore) { self.store = store }

    func reconcile(progress: @escaping @MainActor @Sendable (LibraryIndex, SyncProgress) -> Void) async throws -> LibraryIndex {
        guard !running else { throw StorageError.busy }
        running = true; defer { running = false }
        let lease = try await store.acquireLease()
        defer { withExtendedLifetime(lease) {} }
        let snapshot = try await store.read()
        guard let selected = snapshot.index.album else { return snapshot.index }
        let album: AlbumSelection
        let candidates: [PhotoCandidate]
        do { (album, candidates) = try await photos.candidates(in: selected.id) }
        catch PhotosError.missingAlbum {
            try await store.select(nil, lease: lease, notice: "That Photos album no longer exists. Choose another album.")
            let index = try await store.read().index
            AppEnvironment.mirrorPreferences(index)
            return index
        }
        let existingFiles = try await store.cachedFilenames()
        let plan = ReconciliationPlan(existing: snapshot.index.records, assets: candidates.map(\.metadata),
            fileExists: { existingFiles.contains($0) })
        let imports = Set(plan.toImport.map(\.id))
        var records = Dictionary(plan.unchanged.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let order = candidates.map { $0.metadata.id }
        func index(completed: Bool = false) -> LibraryIndex {
            LibraryIndex(album: album, records: order.compactMap { records[$0] },
                lastCompletedSync: completed ? Date() : nil)
        }
        // Publish removals before importing. A nil completion date makes interrupted work retryable.
        try await store.commit(index(), lease: lease)
        await progress(index(), SyncProgress(completed: 0, total: plan.toImport.count))
        var completed = 0
        for candidate in candidates where imports.contains(candidate.metadata.id) {
            try Task.checkCancellation()
            let filename = UUID().uuidString + ".gif"
            let finalURL = try store.fileURL(filename)
            let staging = store.gifsDirectory.appendingPathComponent(UUID().uuidString + ".partial")
            do {
                try await photos.writeOriginal(candidate, to: staging)
                try Task.checkCancellation()
                guard let source = CGImageSourceCreateWithURL(staging as CFURL, nil),
                      let type = CGImageSourceGetType(source), UTType(type as String)?.conforms(to: .gif) == true,
                      CGImageSourceGetCount(source) > 0 else { throw StorageError.corruptIndex }
                let handle = try FileHandle(forReadingFrom: staging)
                let size = try handle.seekToEnd(); try handle.close()
                try FileManager.default.moveItem(at: staging, to: finalURL)
                records[candidate.metadata.id] = GIFRecord(metadata: candidate.metadata, cachedFilename: filename,
                    byteSize: Int64(size), availability: .cached)
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: staging)
                throw CancellationError()
            } catch {
                try? FileManager.default.removeItem(at: staging)
                if PHPhotoLibrary.authorizationStatus(for: .readWrite) != .authorized { throw PhotosError.fullAccessRequired }
                let nsError = error as NSError
                if nsError.domain == NSCocoaErrorDomain { throw error }
                // Photos local-resource failures are retried on the next sync without downloading.
                let state: AssetAvailability = nsError.domain == PHPhotosErrorDomain ? .unavailable : .failed
                records[candidate.metadata.id] = GIFRecord(metadata: candidate.metadata, availability: state)
                LocalLog.photos.notice("A local GIF resource was unavailable; no download was attempted.")
            }
            completed += 1
            if completed % 4 == 0 || completed == plan.toImport.count {
                let partial = index()
                try await store.commit(partial, lease: lease)
                await progress(partial, SyncProgress(completed: completed, total: plan.toImport.count))
            }
        }
        try Task.checkCancellation()
        let final = index(completed: true)
        try await store.commit(final, lease: lease)
        try await store.prune(keeping: Set(final.records.compactMap(\.cachedFilename)), lease: lease)
        AppEnvironment.mirrorPreferences(final)
        LocalLog.sync.info("Local reconciliation completed: \(final.cachedCount) cached GIFs.")
        return final
    }
}
