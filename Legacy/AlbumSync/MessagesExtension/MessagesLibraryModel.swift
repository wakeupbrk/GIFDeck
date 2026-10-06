import Foundation
import SwiftUI
import GIFDeckCore
@preconcurrency import Photos

@MainActor final class MessagesLibraryModel: ObservableObject {
    @Published var index = LibraryIndex()
    @Published var errorMessage: String?
    @Published var refreshHint: String?
    @Published var isRefreshing = false
    @Published var isInserting = false
    @Published var status: String?
    @Published var isActive = false
    let store: LibraryStore?
    private let engine: SyncEngine?
    private var refreshTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var observer: PhotosChangeObserver?
    private var refreshAgain = false
    init() {
        do {
            let store = try AppEnvironment.makeStore()
            self.store = store; engine = SyncEngine(store: store)
        } catch { store = nil; engine = nil; errorMessage = error.localizedDescription }
    }
    func activate() {
        deactivate(); isActive = true; status = nil
        pollTask = Task { [weak self] in
            guard let self else { return }
            await reload()
            refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
                await reload()
            }
        }
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized {
            let observer = PhotosChangeObserver { [weak self] in
                Task { @MainActor [weak self] in self?.refresh() }
            }
            self.observer = observer; PHPhotoLibrary.shared().register(observer)
        }
    }
    func deactivate() {
        isActive = false; refreshAgain = false
        refreshTask?.cancel(); pollTask?.cancel()
        if let observer { PHPhotoLibrary.shared().unregisterChangeObserver(observer) }
        observer = nil
    }
    private func reload() async {
        guard let store else { return }
        do {
            let snapshot = try await store.read()
            if index != snapshot.index {
                index = snapshot.index
                if index.lastCompletedSync != nil && !isRefreshing { refreshHint = nil }
            }
            if snapshot.recoveredCorruption { refreshHint = "Open GIFDeck to rebuild the library." }
        } catch { errorMessage = error.localizedDescription }
    }
    func refresh() {
        guard let engine, index.album != nil, isActive else { return }
        guard !isRefreshing else { refreshAgain = true; return }
        // Extensions never prompt for Photos permission. Use access only if the OS reports it granted here.
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            if index.lastCompletedSync == nil || Date().timeIntervalSince(index.lastCompletedSync ?? .distantPast) > 300 {
                refreshHint = "Open GIFDeck to refresh."
            }
            return
        }
        isRefreshing = true
        refreshTask = Task { [weak self] in
            guard let self else { return }
            defer {
                isRefreshing = false
                if refreshAgain && isActive { refreshAgain = false; refresh() }
            }
            do {
                index = try await engine.reconcile { [weak self] index, _ in self?.index = index }
                refreshHint = nil; errorMessage = nil
            } catch is CancellationError { }
            catch StorageError.busy { refreshHint = "GIFDeck is updating the library…" }
            catch { refreshHint = "Open GIFDeck to refresh."; LocalLog.messages.notice("Extension refresh was unavailable; showing the local cache.") }
        }
    }
    func openingFailed() {
        errorMessage = "iOS couldn’t open GIFDeck from Messages. Open GIFDeck from your Home Screen, then return here."
    }
}
