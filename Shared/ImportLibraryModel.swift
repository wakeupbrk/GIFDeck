import Foundation
import SwiftUI
import PhotosUI
import GIFDeckCore

@MainActor final class ImportLibraryModel: ObservableObject {
    @Published var index = LibraryIndex()
    @Published var errorMessage: String?
    @Published var status: String?
    @Published var isImporting = false
    @Published var isInserting = false
    @Published var isActive = false
    @Published var completed = 0
    @Published var total = 0
    let store: LibraryStore?
    private let library: ImportedLibrary?
    private var importTask: Task<Void, Never>?
    init(storeFactory: () throws -> LibraryStore = AppEnvironment.makeImportedStore) {
        do {
            let store = try storeFactory()
            self.store = store; library = ImportedLibrary(store: store)
        } catch { store = nil; library = nil; errorMessage = error.localizedDescription }
    }
    func activate() {
        isActive = true
        Task { await reload() }
    }
    func deactivate() { isActive = false }
    func reload() async {
        guard let store else { return }
        do {
            let snapshot = try await store.read()
            index = snapshot.index
            if snapshot.recoveredCorruption {
                errorMessage = "The saved library index is damaged. Your files are retained. Restore from your originals or a backup of the library."
            }
        } catch { errorMessage = error.localizedDescription }
    }
    func importPhotos(_ items: [PhotosPickerItem]) {
        guard begin(count: items.count), let library else { return }
        importTask = Task { [weak self] in
            guard let self else { return }
            var added = 0; var duplicates = 0; var failed = 0
            defer { finish(added: added, duplicates: duplicates, failed: failed) }
            for item in items {
                if Task.isCancelled { break }
                do {
                    guard let photo = try await item.loadTransferable(type: ImportedPhoto.self) else { throw ImportError.missingImage }
                    defer { try? FileManager.default.removeItem(at: photo.url.deletingLastPathComponent()) }
                    try Task.checkCancellation()
                    let result = try await library.add(file: photo.url)
                    index = result.index
                    if result.added { added += 1 } else { duplicates += 1 }
                } catch is CancellationError { break }
                catch { failed += 1; errorMessage = error.localizedDescription }
                completed += 1
            }
        }
    }
    func importFiles(_ urls: [URL]) {
        guard begin(count: urls.count), let library else { return }
        importTask = Task { [weak self] in
            guard let self else { return }
            var added = 0; var duplicates = 0; var failed = 0
            defer { finish(added: added, duplicates: duplicates, failed: failed) }
            for url in urls {
                if Task.isCancelled { break }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let result = try await library.add(file: url)
                    index = result.index
                    if result.added { added += 1 } else { duplicates += 1 }
                } catch is CancellationError { break }
                catch { failed += 1; errorMessage = error.localizedDescription }
                completed += 1
            }
        }
    }
    private func begin(count: Int) -> Bool {
        guard count > 0, !isImporting, !isInserting, library != nil else { return false }
        isImporting = true; errorMessage = nil; status = nil; completed = 0; total = count
        return true
    }
    private func finish(added: Int, duplicates: Int, failed: Int) {
        isImporting = false; importTask = nil
        status = "Added \(added) image\(added == 1 ? "" : "s")."
        if duplicates > 0 { status? += " \(duplicates) already in your library." }
        if failed > 0 { status? += " \(failed) couldn’t be imported; try Add Files." }
        if completed < total { status? += " Import stopped; saved images are kept." }
    }
    func cancelImport() { importTask?.cancel() }
    func remove(_ record: GIFRecord) {
        guard let library, !isImporting, !isInserting else { return }
        Task {
            do { index = try await library.remove(id: record.id); status = "Removed from GIFDeck. Your original is untouched." }
            catch { errorMessage = error.localizedDescription }
        }
    }
}
