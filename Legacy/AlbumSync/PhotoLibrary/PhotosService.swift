@preconcurrency import Photos
import UniformTypeIdentifiers
import GIFDeckCore
import Foundation

enum PhotosError: LocalizedError {
    case fullAccessRequired, missingAlbum
    var errorDescription: String? {
        switch self {
        case .fullAccessRequired: "Full Photos Access is required to automatically follow an album."
        case .missingAlbum: "That Photos album no longer exists."
        }
    }
}

struct AlbumChoice: Identifiable, Sendable {
    let selection: AlbumSelection
    let gifCount: Int
    var id: String { selection.id }
}

/// PhotoKit references are immutable resources, confined to sync work, never UI state.
struct PhotoCandidate: @unchecked Sendable {
    let metadata: AssetMetadata
    let resource: PHAssetResource
}

actor PhotosService {
    func albums() throws -> [AlbumChoice] {
        try requireFullAccess()
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var choices: [AlbumChoice] = []
        collections.enumerateObjects { collection, _, _ in
            let assets = PHAsset.fetchAssets(in: collection, options: Self.imageOptions())
            var count = 0
            assets.enumerateObjects { asset, _, _ in
                if Self.gifResource(for: asset) != nil { count += 1 }
            }
            choices.append(AlbumChoice(selection: AlbumSelection(id: collection.localIdentifier,
                name: collection.localizedTitle ?? "Untitled Album"), gifCount: count))
        }
        return choices.sorted { $0.selection.name.localizedStandardCompare($1.selection.name) == .orderedAscending }
    }
    func candidates(in albumID: String) throws -> (AlbumSelection, [PhotoCandidate]) {
        try requireFullAccess()
        let results = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil)
        guard let album = results.firstObject else { throw PhotosError.missingAlbum }
        let assets = PHAsset.fetchAssets(in: album, options: Self.imageOptions())
        var candidates: [PhotoCandidate] = []
        assets.enumerateObjects { asset, _, _ in
            guard let resource = Self.gifResource(for: asset) else { return }
            candidates.append(PhotoCandidate(metadata: AssetMetadata(id: asset.localIdentifier,
                originalFilename: resource.originalFilename, modificationDate: asset.modificationDate,
                creationDate: asset.creationDate, resourceUTI: resource.uniformTypeIdentifier,
                pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight), resource: resource))
        }
        return (AlbumSelection(id: album.localIdentifier, name: album.localizedTitle ?? "Untitled Album"), candidates)
    }
    func writeOriginal(_ candidate: PhotoCandidate, to url: URL) async throws {
        try requireFullAccess()
        let options = PHAssetResourceRequestOptions()
        // This is a privacy invariant. No retry enables network access.
        options.isNetworkAccessAllowed = false
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            PHAssetResourceManager.default().writeData(for: candidate.resource, toFile: url, options: options) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }
    private func requireFullAccess() throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { throw PhotosError.fullAccessRequired }
    }
    private static func imageOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return options
    }
    private static func gifResource(for asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        // Prefer the original photo over an edited full-size rendition.
        for type in [PHAssetResourceType.photo, .fullSizePhoto] {
            if let resource = resources.first(where: { resource in
                resource.type == type && ((UTType(resource.uniformTypeIdentifier)?.conforms(to: .gif) ?? false)
                    || GIFDetection.isGIF(uti: resource.uniformTypeIdentifier, filename: resource.originalFilename))
            }) { return resource }
        }
        return nil
    }
}

final class PhotosChangeObserver: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let changed: @Sendable () -> Void
    init(changed: @escaping @Sendable () -> Void) { self.changed = changed }
    func photoLibraryDidChange(_ changeInstance: PHChange) { changed() }
}
