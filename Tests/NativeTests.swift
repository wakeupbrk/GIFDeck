import XCTest
import ImageIO
import UniformTypeIdentifiers
import GIFDeckCore
@testable import GIFDeck

final class NativeTests: XCTestCase {
    func testGIFSourceRemainsAnimated() throws {
        let data = try XCTUnwrap(Data(base64Encoded: "R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAQABAAAIBAABBAQAIfkEAAoAAAAsAAAAAAEAAQCBAAD/AAAAAAAAAAAACAQAAQQEADs="))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.gif.identifier)
    }
    func testContainingAppDoesNotRequireAlbumPermissionOrSharedGroup() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "GIFDeckAppGroup"))
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription"))
    }
}
