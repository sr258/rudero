// Renders the app icon SVGs in this folder into AppIcon.appiconset.
// Run from the repo root: swift docs/app-icon/render.swift
import AppKit

let source = URL(fileURLWithPath: "docs/app-icon")
let target = URL(fileURLWithPath: "app/Rower/Resources/Assets.xcassets/AppIcon.appiconset")

func render(_ svg: String, to png: String, size: Int, opaque: Bool) {
    guard let image = NSImage(contentsOf: source.appendingPathComponent(svg)) else {
        fatalError("Cannot load \(svg)")
    }
    let info = opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try! data.write(to: target.appendingPathComponent(png))
}

// iOS: one 1024 image per appearance; the App Store requires no alpha.
render("icon.svg", to: "icon-ios.png", size: 1024, opaque: true)
render("icon-dark.svg", to: "icon-ios-dark.png", size: 1024, opaque: true)
render("icon-tinted.svg", to: "icon-ios-tinted.png", size: 1024, opaque: true)

// macOS: inset rounded square with transparent margin, all sizes.
for size in [16, 32, 64, 128, 256, 512, 1024] {
    render("icon-macos.svg", to: "icon-mac-\(size).png", size: size, opaque: false)
}
