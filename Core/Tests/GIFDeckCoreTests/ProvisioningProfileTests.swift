import Foundation
import XCTest
@testable import GIFDeckCore

final class ProvisioningProfileTests: XCTestCase {
    func testReadsAllowedGroupsFromCMSWrappedXML() throws {
        let plist: [String: Any] = ["Entitlements": ["com.apple.security.application-groups": ["group.example.gifdeck"]]]
        let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        var wrapped = Data([0x30, 0x82, 0x00, 0x00]); wrapped.append(xml); wrapped.append(Data([0x00, 0xff]))
        let summary = try XCTUnwrap(ProvisioningProfileSummary.read(wrapped))
        XCTAssertTrue(summary.lists("group.example.gifdeck"))
        XCTAssertFalse(summary.lists("group.another.app"))
    }
    func testEmptyGroupsCannotAuthorizeSharedLibrary() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["Entitlements": ["com.apple.security.application-groups": [String]()]], format: .xml, options: 0)
        let summary = try XCTUnwrap(ProvisioningProfileSummary.read(data))
        XCTAssertFalse(summary.lists("group.example.gifdeck"))
        XCTAssertTrue(summary.appGroups.isEmpty)
    }
    func testMalformedProfileDoesNotReportAccess() {
        XCTAssertNil(ProvisioningProfileSummary.read(Data("unreadable profile".utf8)))
        XCTAssertNil(ProvisioningProfileSummary.read(Data("<?xml truncated".utf8)))
    }
}
