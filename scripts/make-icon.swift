// 用法：swift scripts/make-icon.swift <输出.iconset 目录>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(points * scale)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let box = NSRect(x: px * 0.1, y: px * 0.1, width: px * 0.8, height: px * 0.8)
        let shape = NSBezierPath(roundedRect: box, xRadius: px * 0.18, yRadius: px * 0.18)
        NSGradient(starting: NSColor(red: 0.16, green: 0.20, blue: 0.30, alpha: 1),
                   ending: NSColor(red: 0.05, green: 0.55, blue: 0.75, alpha: 1))!.draw(in: shape, angle: 60)
        let config = NSImage.SymbolConfiguration(pointSize: px * 0.42, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        let symbol = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
        symbol.draw(in: NSRect(x: (px - symbol.size.width) / 2, y: (px - symbol.size.height) / 2,
                               width: symbol.size.width, height: symbol.size.height))
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    }
}
