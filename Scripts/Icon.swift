import AppKit

for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        image.size = NSSize(width: 1024, height: 1024)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)!
        let tile = NSBezierPath(roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 191, yRadius: 191)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -14)
        shadow.shadowBlurRadius = 25
        shadow.shadowColor = .black.withAlphaComponent(0.35)
        shadow.set()
        NSColor.black.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        let top = NSColor(srgbRed: 0.08, green: 0.36, blue: 0.35, alpha: 1)
        let base = NSColor(srgbRed: 0.01, green: 0.10, blue: 0.13, alpha: 1)
        NSGradient(starting: top, ending: base)!.draw(in: tile, angle: -65)
        tile.lineWidth = 8
        NSColor.white.withAlphaComponent(0.15).setStroke()
        tile.stroke()
        let bright = NSColor(srgbRed: 0.78, green: 1, blue: 0.90, alpha: 1)
        let deep = NSColor(srgbRed: 0.17, green: 0.86, blue: 0.68, alpha: 1)
        for (index, h) in [142, 322, 506, 264, 386, 164].enumerated() {
            let rect = NSRect(x: 222 + 102 * index, y: 512 - h/2, width: 70, height: h)
            let bar = NSBezierPath(roundedRect: rect, xRadius: 35, yRadius: 35)
            NSGradient(starting: bright, ending: deep)!.draw(in: bar, angle: -90)
        }
        NSGraphicsContext.restoreGraphicsState()
        let file = ".build/AppIcon.iconset/icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
    }
}
