// Monta scripts/AppIcon.icns a partir de design/logo.png: `swift scripts/gerar-icone.swift`
import AppKit

let logo = NSImage(contentsOfFile: "design/logo.png")!
let iconset = URL(filePath: NSTemporaryDirectory()).appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func draw(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.imageInterpolation = .high
    // Grade de ícones do macOS: quadrado de 824 num quadro de 1024.
    let unit = CGFloat(size) / 1024
    let tile = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185 * unit, yRadius: 185 * unit)
    NSGradient(starting: color(0x15171C), ending: color(0x0A0B0E))!.draw(in: shape, angle: -90)
    let border = NSBezierPath(
        roundedRect: tile.insetBy(dx: 3 * unit, dy: 3 * unit), xRadius: 182 * unit, yRadius: 182 * unit)
    border.lineWidth = 6 * unit
    NSColor.white.withAlphaComponent(0.14).setStroke()
    border.stroke()
    let side = 675 * unit
    logo.draw(in: NSRect(x: (CGFloat(size) - side) / 2, y: (CGFloat(size) - side) / 2, width: side, height: side))
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: iconset.appending(path: "icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: iconset.appending(path: "icon_\(base)x\(base)@2x.png"))
}
try! draw(1024).write(to: URL(filePath: NSTemporaryDirectory()).appending(path: "icone-previa.png"))

let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", "scripts/AppIcon.icns"]
try! tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
