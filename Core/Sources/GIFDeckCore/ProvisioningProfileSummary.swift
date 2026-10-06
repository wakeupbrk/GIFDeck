import Foundation

/// Diagnostic information from the embedded profile. This is not signature
/// validation or authorization; iOS alone grants access to a group container.
public struct ProvisioningProfileSummary: Equatable, Sendable {
    public let appGroups: [String]
    public static func read(_ data: Data) -> ProvisioningProfileSummary? {
        guard data.count <= 8 * 1024 * 1024 else { return nil }
        let plistData: Data
        if let start = data.range(of: Data("<?xml".utf8)),
           let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) {
            plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        } else { plistData = data }
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return nil }
        let groups = entitlements["com.apple.security.application-groups"] as? [String] ?? []
        return ProvisioningProfileSummary(appGroups: groups)
    }
    public func lists(_ group: String) -> Bool {
        !group.isEmpty && (appGroups.contains(group) || appGroups.contains("*"))
    }
}
