// Renders Resources/AppIcon.icns and docs/images/icon.png. Run: swift scripts/make-icon.swift
import AppKit

func render(_ size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    let ctx = NSGraphicsContext.current!.cgContext
    let s = size / 1024
    // Squircle tile: deep sea at night.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(red: 0.10, green: 0.16, blue: 0.30, alpha: 1), NSColor(red: 0.03, green: 0.05, blue: 0.11, alpha: 1)])!
        .draw(in: tile, angle: -90)
    tile.addClip()
    // Waterline glow
    let g = NSGradient(colors: [NSColor(red: 0.3, green: 0.75, blue: 1, alpha: 0.45), NSColor(red: 0.3, green: 0.75, blue: 1, alpha: 0)])!
    g.draw(fromCenter: NSPoint(x: 512 * s, y: 600 * s), radius: 0, toCenter: NSPoint(x: 512 * s, y: 600 * s), radius: 420 * s, options: [])
    // Three decks, the lower two lit.
    let decks: [(CGFloat, CGFloat, [NSColor])] = [
        (640, 0.95, [NSColor(white: 1, alpha: 0.95), NSColor(white: 0.85, alpha: 0.95)]),
        (500, 1.0, [NSColor(red: 0.35, green: 0.8, blue: 1, alpha: 1), NSColor(red: 0.25, green: 0.55, blue: 1, alpha: 1)]),
        (360, 1.0, [NSColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1), NSColor(red: 0.2, green: 0.7, blue: 0.85, alpha: 1)]),
    ]
    for (i, (y, _, colors)) in decks.enumerated() {
        let inset = CGFloat(i) * 30
        let r = NSBezierPath(roundedRect: NSRect(x: (240 + inset) * s, y: y * s, width: (544 - inset * 2) * s, height: 96 * s), xRadius: 30 * s, yRadius: 30 * s)
        ctx.saveGState()
        if i > 0 { ctx.setShadow(offset: .zero, blur: 50 * s, color: colors[0].withAlphaComponent(0.8).cgColor) }
        NSGradient(colors: colors)!.draw(in: r, angle: 0)
        ctx.restoreGState()
        // Status lights on each deck
        for j in 0..<3 {
            let dot = NSBezierPath(ovalIn: NSRect(x: (300 + inset + CGFloat(j) * 52) * s, y: (y + 34) * s, width: 28 * s, height: 28 * s))
            NSColor(red: 0.04, green: 0.07, blue: 0.14, alpha: i == 0 ? 0.55 : 0.4).setFill()
            dot.fill()
        }
    }
    // Glass highlight
    let hl = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 560 * s, width: 824 * s, height: 364 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0)])!.draw(in: hl, angle: -90)
    img.unlockFocus()
    return img
}

let fm = FileManager.default
let set = URL(fileURLWithPath: "build/AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let rep = NSBitmapImageRep(data: render(CGFloat(base * scale)).tiffRepresentation!)!
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
try! NSBitmapImageRep(data: render(1024).tiffRepresentation!)!.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: "docs/images/icon.png"))
print("Wrote Resources/AppIcon.icns and docs/images/icon.png")
