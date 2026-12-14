import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Export the approved artwork; the mask only removes the presentation backdrop.
// Run from the project root with: swift scripts/export_app_icon.swift
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let sourceURL = root.appendingPathComponent("DesignAssets/AppIcon/approved-preview.png")
let assetsURL = root.appendingPathComponent("MiniCalendar/Resources/Assets.xcassets/AppIcon.appiconset")
let masterURL = root.appendingPathComponent("DesignAssets/AppIcon/app-icon-master.png")
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func fail(_ message: String) -> Never {
    fputs("\(message)\n", stderr)
    exit(1)
}

guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fail("Cannot read approved icon artwork")
}

func context(_ pixels: Int) -> CGContext {
    guard let result = CGContext(data: nil, width: pixels, height: pixels,
                                 bitsPerComponent: 8, bytesPerRow: pixels * 4,
                                 space: colorSpace,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fail("Cannot create icon export context")
    }
    result.interpolationQuality = .high
    return result
}

func write(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fail("Cannot create \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("Cannot save \(url.path)") }
}

// The approved 1254px preview places its white tile at approximately 7.5% inset.
// Match that enclosure; all cat, calendar, numeral and internal shading are kept.
let masterContext = context(1024)
let enclosure = CGRect(x: 78, y: 78, width: 868, height: 868)
let enclosurePath = CGPath(roundedRect: enclosure, cornerWidth: 210,
                           cornerHeight: 210, transform: nil)
masterContext.addPath(enclosurePath)
masterContext.clip()
masterContext.draw(artwork, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
guard let master = masterContext.makeImage() else { fail("Cannot create master icon") }
write(master, to: masterURL)

struct Catalog: Decodable {
    struct Icon: Decodable { let filename: String; let size: String; let scale: String }
    let images: [Icon]
}
let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: assetsURL.appendingPathComponent("Contents.json")))
for icon in catalog.images {
    guard let points = Int(icon.size.split(separator: "x")[0]),
          let scale = Int(icon.scale.dropLast()) else { fail("Invalid catalog size") }
    let pixels = points * scale
    let output = context(pixels)
    output.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    guard let image = output.makeImage() else { fail("Cannot render \(icon.filename)") }
    write(image, to: assetsURL.appendingPathComponent(icon.filename))
    print("\(icon.filename): \(pixels)×\(pixels), RGBA")
}
