// Renders the DiskPulse app icon and builds Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift   (run from the project folder)
import AppKit

enum IconError: Error {
    case render(Int)
}

/// The rounded square with a soft shadow and a teal-to-blue gradient, on the macOS icon grid.
func drawBackground(in context: CGContext, side: CGFloat) {
    let inset = side * 100 / 1024
    let rect = CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
    let radius = side * 185 / 1024
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -side * 10 / 1024),
        blur: side * 24 / 1024,
        color: NSColor.black.withAlphaComponent(0.3).cgColor
    )
    context.addPath(path)
    context.setFillColor(NSColor.black.cgColor)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(path)
    context.clip()
    let colors =
        [
            NSColor(red: 0.07, green: 0.72, blue: 0.62, alpha: 1).cgColor,
            NSColor(red: 0.13, green: 0.40, blue: 0.95, alpha: 1).cgColor,
        ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }
    context.restoreGState()
}

/// The white drive symbol in the middle.
func drawSymbol(side: CGFloat) {
    let config = NSImage.SymbolConfiguration(pointSize: side * 0.40, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: nil)?
        .withSymbolConfiguration(config)
    {
        let size = symbol.size
        symbol.draw(
            in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)
        )
    }
}

func render(_ pixels: Int) throws -> Data {
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ),
        let graphics = NSGraphicsContext(bitmapImageRep: rep)
    else { throw IconError.render(pixels) }

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    drawBackground(in: graphics.cgContext, side: CGFloat(pixels))
    drawSymbol(side: CGFloat(pixels))

    guard let png = rep.representation(using: .png, properties: [:]) else { throw IconError.render(pixels) }
    return png
}

let iconset = URL(filePath: "build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appending(path: "icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appending(path: "icon_\(base)x\(base)@2x.png"))
}
try render(1024).write(to: URL(filePath: "build/AppIcon-1024.png"))
print("Wrote \(iconset.path). Next: iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns")
