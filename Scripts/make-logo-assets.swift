// Derives Blinko's UI mark and app icon from the source Figma export.
// Run from the repo root: swift Scripts/make-logo-assets.swift
//
// The export is a branding sheet; the centre 480x480 tile is the app mark.
// The UI images are black with alpha so NSImage can use them as template
// images (menu bar + tinted nudge icon).

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let sourceURL = root.appendingPathComponent("Blinko Logo.png")
let assetsURL = root.appendingPathComponent("Sources/Blinko/Assets")
let iconURL = root.appendingPathComponent("Resources/AppIcon.icns")

guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil),
      let mark = sheet.cropping(to: CGRect(x: 580, y: 100, width: 480, height: 480))
else {
    fatalError("Cannot read the centre mark from \(sourceURL.path)")
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        fatalError("Cannot create PNG destination at \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Cannot write PNG at \(url.path)")
    }
}

func context(size: Int) -> CGContext {
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Cannot create \(size)x\(size) bitmap context")
    }
    return ctx
}

/// Black mark with an alpha channel taken from the source's darkness, so the
/// dark square is opaque and the white eye area is a cut-out.
func template(size: Int, opacity: CGFloat) -> CGImage {
    let ctx = context(size: size)
    ctx.draw(mark, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let data = ctx.data else { fatalError("No bitmap data") }

    for index in 0..<(size * size) {
        let offset = index * 4
        let r = Int(data.load(fromByteOffset: offset, as: UInt8.self))
        let g = Int(data.load(fromByteOffset: offset + 1, as: UInt8.self))
        let b = Int(data.load(fromByteOffset: offset + 2, as: UInt8.self))
        let luminance = (r * 299 + g * 587 + b * 114) / 1000
        let alpha = max(0, min(255, Int(CGFloat(235 - luminance) * 255 / 205 * opacity)))
        data.storeBytes(of: 0, toByteOffset: offset, as: UInt8.self)
        data.storeBytes(of: 0, toByteOffset: offset + 1, as: UInt8.self)
        data.storeBytes(of: 0, toByteOffset: offset + 2, as: UInt8.self)
        data.storeBytes(of: UInt8(alpha), toByteOffset: offset + 3, as: UInt8.self)
    }
    guard let image = ctx.makeImage() else { fatalError("Cannot make template image") }
    return image
}

func tile(size: Int) -> CGImage {
    let ctx = context(size: size)
    ctx.draw(mark, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let image = ctx.makeImage() else { fatalError("Cannot make icon tile") }
    return image
}

try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
writePNG(template(size: 128, opacity: 1), to: assetsURL.appendingPathComponent("blinko-mark.png"))
writePNG(template(size: 128, opacity: 0.5), to: assetsURL.appendingPathComponent("blinko-mark-dim.png"))

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent(
    "BlinkoAppIcon.iconset", isDirectory: true
)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let iconSizes: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]
for entry in iconSizes {
    writePNG(tile(size: entry.pixels), to: iconset.appendingPathComponent(entry.name))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", iconURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fatalError("iconutil failed with status \(iconutil.terminationStatus)")
}
try? FileManager.default.removeItem(at: iconset)

print("Wrote \(assetsURL.path)/blinko-mark{,-dim}.png and \(iconURL.path)")
