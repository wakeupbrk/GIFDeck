import Foundation
import GIFDeckCore
import os

enum AppEnvironment {
    /// Messages owns its persistent sandbox. No App Group or containing-app access required.
    static func makeImportedStore() throws -> LibraryStore {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try LibraryStore(root: support.appendingPathComponent("GIFDeck/ImportedLibrary", isDirectory: true))
    }
}

enum LocalLog {
    static let messages = Logger(subsystem: "GIFDeck", category: "Messages")
}
