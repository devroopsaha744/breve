// Draws the app icon. Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 1024)
        transform.concat()

        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
        NSColor(white: 0.07, alpha: 1).setFill()
        tile.fill()

        let curve = NSBezierPath()
        curve.move(to: NSPoint(x: 392, y: 548))
        curve.curve(to: NSPoint(x: 632, y: 548), controlPoint1: NSPoint(x: 440, y: 450), controlPoint2: NSPoint(x: 584, y: 450))
        curve.lineWidth = 32
        curve.lineCapStyle = .round
        NSColor.white.setStroke()
        curve.stroke()

        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    }
}
