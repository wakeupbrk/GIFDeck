import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
func render(width: Int, height: Int, url: URL) throws {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
    context.setFillColor(CGColor(red: 0.055, green: 0.085, blue: 0.11, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let size = CGFloat(min(width, height))
    context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
    context.scaleBy(x: size / 1024, y: size / 1024)
    // Original simple media-loop mark, legible at drawer icon sizes.
    context.setStrokeColor(CGColor(red: 0.35, green: 0.85, blue: 0.77, alpha: 1))
    context.setLineWidth(66); context.setLineCap(.round); context.setLineJoin(.round)
    context.addPath(CGPath(roundedRect: CGRect(x: -215, y: -140, width: 430, height: 280), cornerWidth: 45, cornerHeight: 45, transform: nil))
    context.strokePath()
    context.setFillColor(CGColor(red: 0.94, green: 0.97, blue: 0.96, alpha: 1))
    let play = CGMutablePath(); play.move(to: CGPoint(x: -42, y: -70)); play.addLine(to: CGPoint(x: 75, y: 0)); play.addLine(to: CGPoint(x: -42, y: 70)); play.closeSubpath()
    context.addPath(play); context.fillPath()
    context.setStrokeColor(CGColor(red: 0.94, green: 0.97, blue: 0.96, alpha: 1)); context.setLineWidth(50)
    let top = CGMutablePath(); top.move(to: CGPoint(x: -220, y: 265)); top.addCurve(to: CGPoint(x: 230, y: 250), control1: CGPoint(x: -80, y: 360), control2: CGPoint(x: 145, y: 355))
    context.addPath(top); context.strokePath()
    let bottom = CGMutablePath(); bottom.move(to: CGPoint(x: 220, y: -265)); bottom.addCurve(to: CGPoint(x: -230, y: -250), control1: CGPoint(x: 80, y: -360), control2: CGPoint(x: -145, y: -355))
    context.addPath(bottom); context.strokePath()
    for direction in [CGFloat(1), CGFloat(-1)] {
        context.saveGState(); context.scaleBy(x: direction, y: direction)
        let arrow = CGMutablePath(); arrow.move(to: CGPoint(x: 160, y: 245)); arrow.addLine(to: CGPoint(x: 244, y: 232)); arrow.addLine(to: CGPoint(x: 250, y: 318))
        context.addPath(arrow); context.strokePath(); context.restoreGState()
    }
    guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}
func writeJSON(_ object: Any, to url: URL) throws {
    try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: url)
}
let app = root.appendingPathComponent("Resources/AppAssets.xcassets/AppIcon.appiconset")
let messages = root.appendingPathComponent("Resources/MessagesAssets.xcassets/iMessage App Icon.stickersiconset")
for folder in [app, messages] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
let appImage = "AppIcon.png"
try render(width: 1024, height: 1024, url: app.appendingPathComponent(appImage))
try writeJSON(["images": [["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": appImage]], "info": ["author": "xcode", "version": 1]], to: app.appendingPathComponent("Contents.json"))
let template = URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/Library/Xcode/Templates/Project Templates/iOS/Application Extension/Sticker Pack Extension Component.xctemplate/Stickers.xcstickers/iMessage App Icon.stickersiconset/Contents.json")
guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: template)) as? [String: Any], var images = object["images"] as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
for i in images.indices {
    guard let size = images[i]["size"] as? String else { continue }
    let dimensions = size.split(separator: "x").compactMap { Double($0) }
    let scale = Double((images[i]["scale"] as? String ?? "1x").replacingOccurrences(of: "x", with: "")) ?? 1
    guard dimensions.count == 2 else { continue }
    let width = Int(dimensions[0] * scale); let height = Int(dimensions[1] * scale)
    let filename = "Messages-\(width)x\(height).png"
    try render(width: width, height: height, url: messages.appendingPathComponent(filename))
    images[i]["filename"] = filename
}
try writeJSON(["images": images, "info": ["author": "xcode", "version": 1]], to: messages.appendingPathComponent("Contents.json"))
for folder in [app.deletingLastPathComponent(), messages.deletingLastPathComponent()] {
    try writeJSON(["info": ["author": "xcode", "version": 1]], to: folder.appendingPathComponent("Contents.json"))
}
// Loose PNGs use the supported CFBundleIconFiles format as well. They allow a
// device build on hosts whose actool cannot run without a simulator runtime.
let looseApp = root.appendingPathComponent("Resources/StandaloneAppIcons")
let looseMessages = root.appendingPathComponent("Resources/StandaloneMessagesIcons")
for folder in [looseApp, looseMessages] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
for points in [29, 40, 60] {
    for scale in [2, 3] {
        try render(width: points * scale, height: points * scale,
                   url: looseApp.appendingPathComponent("GIFDeckIcon\(points)@\(scale)x.png"))
    }
}
for item in images {
    guard let file = item["filename"] as? String else { continue }
    let destination = looseMessages.appendingPathComponent(file)
    if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
    try FileManager.default.copyItem(at: messages.appendingPathComponent(file), to: destination)
}
let accent = root.appendingPathComponent("Resources/AppAssets.xcassets/AccentColor.colorset")
try FileManager.default.createDirectory(at: accent, withIntermediateDirectories: true)
try writeJSON(["colors": [
    ["idiom": "universal", "color": ["color-space": "srgb", "components": ["red": "0.0", "green": "0.40", "blue": "0.35", "alpha": "1.0"]]],
    ["idiom": "universal", "appearances": [["appearance": "luminosity", "value": "dark"]], "color": ["color-space": "srgb", "components": ["red": "0.38", "green": "0.86", "blue": "0.76", "alpha": "1.0"]]]
], "info": ["author": "xcode", "version": 1]], to: accent.appendingPathComponent("Contents.json"))
print("Generated original app icon and \(images.count) Messages icon slots.")
