import Foundation
import SwiftUI
import GIFDeckCore
@preconcurrency import Photos

@MainActor final class LibraryModel: ObservableObject {
    @Published var index = LibraryIndex()
    @Published var isSyncing = false
    @Published var progress: SyncProgress?
    @Published var errorMessage: String?
    @Published var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var albumChoices: [AlbumChoice] = []
    @Published var loadingAlbums = false
    @Published var showAlbumPicker = false
    let store: LibraryStore?
    let storageErrorMessage: String?
    private let engine: SyncEngine?
    private let photos = PhotosService()
    private var syncTask: Task<Void, Never>?
    private var changeTask: Task<Void, Never>?
    private var observer: PhotosChangeObserver?
    private var needsAnotherSync = false
    private var isActive = false
    init(storeFactory: () throws -> LibraryStore = AppEnvironment.makeStore) {
        do {
            let store = try storeFactory()
            self.store = store; engine = SyncEngine(store: store); storageErrorMessage = nil
        } catch {
            store = nil; engine = nil; storageErrorMessage = error.localizedDescription
            errorMessage = error.localizedDescription
        }
    }
    func activate() async {
        isActive = true
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        await reload()
        guard isActive else { return }
        if authorization == .authorized {
            observeIfNeeded()
            if index.album != nil { sync() }
        } else {
            stopObserving()
            if index.album != nil { errorMessage = permissionExplanation }
        }
    }
    func deactivate() {
        isActive = false; needsAnotherSync = false
        stopObserving(); changeTask?.cancel()
        syncTask?.cancel()
    }
    private func stopObserving() {
        if let observer { PHPhotoLibrary.shared().unregisterChangeObserver(observer) }
        observer = nil
    }
    private func observeIfNeeded() {
        guard observer == nil else { return }
        let observer = PhotosChangeObserver { [weak self] in
            Task { @MainActor [weak self] in self?.scheduleChangeSync() }
        }
        self.observer = observer; PHPhotoLibrary.shared().register(observer)
    }
    private func scheduleChangeSync() {
        changeTask?.cancel()
        changeTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            self?.sync()
        }
    }
    var permissionExplanation: String {
        switch authorization {
        case .limited: "Full Photos Access is required to automatically follow an album. Choose Full Access in Settings."
        case .restricted: "Photos access is restricted on this iPhone. Check Screen Time or device restrictions."
        case .denied: "GIFDeck needs access to your Photos library to read your GIF album. Allow Full Access in Settings."
        case .notDetermined: "GIFDeck reads the album you choose so your GIFs can appear in Messages. Your media never leaves this device."
        case .authorized: "GIFDeck reads only the album you choose. Your media never leaves this device."
        @unknown default: "Check Photos access in Settings."
        }
    }
    func chooseAlbum() async {
        guard store != nil else {
            errorMessage = storageErrorMessage ?? StorageError.appGroupUnavailable.localizedDescription
            showAlbumPicker = false
            return
        }
        if authorization == .notDetermined {
            authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            LocalLog.permissions.info("Photos permission request completed.")
        } else { authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite) }
        guard authorization == .authorized else { errorMessage = permissionExplanation; return }
        observeIfNeeded(); errorMessage = nil; loadingAlbums = true; showAlbumPicker = true
        defer { loadingAlbums = false }
        do { albumChoices = try await photos.albums() }
        catch { errorMessage = error.localizedDescription }
    }
    func useAlbum(_ choice: AlbumChoice) async {
        guard let store else {
            errorMessage = storageErrorMessage ?? StorageError.appGroupUnavailable.localizedDescription
            return
        }
        do {
            let (_, candidates) = try await photos.candidates(in: choice.id)
            let lease = try await store.acquireLease()
            try await store.select(choice.selection, lease: lease,
                retainingAssetIDs: Set(candidates.map { $0.metadata.id }))
            withExtendedLifetime(lease) {}
            showAlbumPicker = false; errorMessage = nil
            await reload(); AppEnvironment.mirrorPreferences(index)
            sync()
        } catch { errorMessage = error.localizedDescription }
    }
    func sync() {
        guard isActive, let engine, index.album != nil else { return }
        guard !isSyncing else { needsAnotherSync = true; return }
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard authorization == .authorized else { errorMessage = permissionExplanation; return }
        isSyncing = true; errorMessage = nil
        syncTask = Task { [weak self] in
            guard let self else { return }
            defer {
                isSyncing = false; progress = nil
                if needsAnotherSync { needsAnotherSync = false; sync() }
            }
            do {
                index = try await engine.reconcile { [weak self] index, progress in
                    self?.index = index; self?.progress = progress
                }
            } catch is CancellationError { await reload() }
            catch { errorMessage = error.localizedDescription; LocalLog.sync.error("Local reconciliation did not finish.") }
        }
    }
    func clearCache(rebuild: Bool) async {
        guard let store else {
            errorMessage = storageErrorMessage ?? StorageError.appGroupUnavailable.localizedDescription
            return
        }
        do {
            let lease = try await store.acquireLease()
            try await store.clear(lease: lease)
            withExtendedLifetime(lease) {}
            await reload(); AppEnvironment.mirrorPreferences(index); errorMessage = nil
            if rebuild { sync() }
        } catch { errorMessage = error.localizedDescription }
    }
    private func reload() async {
        guard let store else { return }
        do {
            let snapshot = try await store.read(); index = snapshot.index
            if snapshot.recoveredCorruption { LocalLog.cache.notice("Library index will be rebuilt from the selected album.") }
        } catch { errorMessage = error.localizedDescription }
    }
}
