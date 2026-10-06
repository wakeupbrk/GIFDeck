import Foundation

public struct AlbumSelection: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct AssetMetadata: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var originalFilename: String
    public var modificationDate: Date?
    public var creationDate: Date?
    public var resourceUTI: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    public init(id: String, originalFilename: String, modificationDate: Date? = nil,
                creationDate: Date? = nil, resourceUTI: String = "com.compuserve.gif",
                pixelWidth: Int = 0, pixelHeight: Int = 0) {
        self.id = id; self.originalFilename = originalFilename
        self.modificationDate = modificationDate; self.creationDate = creationDate
        self.resourceUTI = resourceUTI; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight
    }
}

public enum AssetAvailability: String, Codable, Sendable { case cached, unavailable, failed }

public struct GIFRecord: Codable, Equatable, Sendable, Identifiable {
    public var metadata: AssetMetadata
    public var cachedFilename: String?
    public var byteSize: Int64?
    public var availability: AssetAvailability
    public var id: String { metadata.id }
    public init(metadata: AssetMetadata, cachedFilename: String? = nil, byteSize: Int64? = nil,
                availability: AssetAvailability = .unavailable) {
        self.metadata = metadata; self.cachedFilename = cachedFilename
        self.byteSize = byteSize; self.availability = availability
    }
}

public struct LibraryIndex: Codable, Equatable, Sendable {
    public static let currentSchema = 1
    public var schemaVersion: Int = currentSchema
    public var album: AlbumSelection?
    public var records: [GIFRecord]
    public var lastCompletedSync: Date?
    public var notice: String?
    public init(album: AlbumSelection? = nil, records: [GIFRecord] = [], lastCompletedSync: Date? = nil,
                notice: String? = nil) {
        self.album = album; self.records = records; self.lastCompletedSync = lastCompletedSync; self.notice = notice
    }
    public var cachedCount: Int { records.filter { $0.availability == .cached }.count }
    public var unavailableCount: Int { records.count - cachedCount }
    public func validate() throws {
        guard schemaVersion == Self.currentSchema else { throw StorageError.unsupportedSchema }
        guard Set(records.map(\.id)).count == records.count,
              records.allSatisfy({ !$0.id.isEmpty && ($0.cachedFilename.map(Self.isSafeMediaName) ?? true)
                  && ($0.availability != .cached || $0.cachedFilename != nil) }),
              album != nil || records.isEmpty else { throw StorageError.corruptIndex }
    }
    public static func isSafeGIFName(_ name: String) -> Bool {
        isSafeMediaName(name) && name.lowercased().hasSuffix(".gif")
    }
    public static func isSafeMediaName(_ name: String) -> Bool {
        !name.isEmpty && name == URL(fileURLWithPath: name).lastPathComponent
            && !name.contains("/") && !name.contains("\\") && !name.hasPrefix(".")
            && ["gif", "png", "jpg", "jpeg", "heic", "heif", "webp", "avif", "tif", "tiff"].contains(URL(fileURLWithPath: name).pathExtension.lowercased())
    }
}

public enum GIFDetection {
    public static func isGIF(uti: String, filename: String) -> Bool {
        uti.lowercased() == "com.compuserve.gif" || uti.lowercased() == "public.gif"
            || URL(fileURLWithPath: filename).pathExtension.lowercased() == "gif"
    }
    public static func hasGIFSignature(_ data: Data) -> Bool {
        let header = data.prefix(6)
        return header == Data("GIF87a".utf8) || header == Data("GIF89a".utf8)
    }
}

public struct ReconciliationPlan: Sendable {
    public let unchanged: [GIFRecord]
    public let toImport: [AssetMetadata]
    public let removed: [GIFRecord]
    public init(existing: [GIFRecord], assets: [AssetMetadata], fileExists: (String) -> Bool) {
        let old = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var unchanged: [GIFRecord] = []
        var imports: [AssetMetadata] = []
        for asset in assets where seen.insert(asset.id).inserted {
            if let record = old[asset.id], record.metadata == asset, record.availability == .cached,
               let file = record.cachedFilename, fileExists(file) {
                unchanged.append(record)
            } else { imports.append(asset) }
        }
        self.unchanged = unchanged; self.toImport = imports
        self.removed = existing.filter { !seen.contains($0.id) }
    }
}
