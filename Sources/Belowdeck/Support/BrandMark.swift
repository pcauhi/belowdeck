import AppKit
import BelowdeckCore
import SwiftUI

/// Loads the bundled marks. In the app they sit in `Contents/Resources/Brands`; in a development build they are
/// read from the source tree.
@MainActor
enum BrandImages {
    private static var cache: [String: NSImage] = [:]

    static let directory: URL? = {
        if let r = Bundle.main.resourceURL?.appendingPathComponent("Brands"), FileManager.default.fileExists(atPath: r.path) { return r }
        // Sources/Belowdeck/Support/BrandMark.swift → Resources/Brands
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Brands")
        return FileManager.default.fileExists(atPath: src.path) ? src : nil
    }()

    static func image(_ name: String, in folder: URL? = nil) -> NSImage? {
        guard let dir = folder ?? directory else { return nil }
        let key = dir.appendingPathComponent(name).path
        if let i = cache[key] { return i }
        // Your own files may be spelled "Acme.svg"; the mark's name is lower case.
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for ext in ["svg", "png", "pdf"] {
            guard let file = files.first(where: { $0.lowercased() == "\(name).\(ext)" }) else { continue }
            if let img = NSImage(contentsOf: dir.appendingPathComponent(file)) {
                cache[key] = img
                return img
            }
        }
        return nil
    }

    static func image(for brand: Brand, dark: Bool) -> NSImage? {
        switch brand.style {
        case .color(adaptive: true): return image("\(brand.id)-\(dark ? "dark" : "light")", in: brand.folder)
        default: return image(brand.id, in: brand.folder)
        }
    }
}

/// A brand mark on a small neutral tile, or an SF Symbol in the same tile when nothing matched, so every row has
/// the same left column. The mark sits `size * 0.2` inside the tile; a full-bleed app icon keeps the tile's corner.
struct BrandTile: View {
    @Environment(\.colorScheme) private var scheme
    var brand: Brand?
    var fallback: String
    var size: CGFloat = 28
    /// Tints the tile when the item is down.
    var alert = false

    var body: some View {
        let t = Theme(scheme)
        let radius = (size * 0.28).rounded()
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(alert ? t.redBG : t.tileFill)
            if let brand, let img = BrandImages.image(for: brand, dark: t.dark) {
                switch brand.style {
                case .icon:
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                        .frame(width: size, height: size)
                        .clipShape(shape)
                case .color:
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .padding(size * 0.18)
                case .mono(let hex):
                    Image(nsImage: img).renderingMode(.template).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .foregroundStyle(BrandColor.ink(hex, dark: t.dark, fallback: t.fg))
                        .padding(size * 0.2)
                }
            } else {
                Image(systemName: fallback)
                    .font(.system(size: size * 0.46, weight: .regular))
                    .foregroundStyle(alert ? t.red : t.fg2)
            }
        }
        .frame(width: size, height: size)
        .overlay(shape.strokeBorder(t.tileRing, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// A mark the size of a line of text, for headers: "[Docker] Docker · [Colima] Colima". Single-colour marks take the
/// text's colour; full-colour marks keep theirs.
struct BrandGlyph: View {
    @Environment(\.colorScheme) private var scheme
    var brand: Brand
    var size: CGFloat = 12

    var body: some View {
        let dark = scheme == .dark
        Group {
            if let img = BrandImages.image(for: brand, dark: dark) {
                switch brand.style {
                case .mono:
                    Image(nsImage: img).renderingMode(.template).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                case .color, .icon:
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// "Docker · Colima" with each name's mark in front of it.
struct ToolLabel: View {
    @Environment(\.colorScheme) private var scheme
    var tool: String
    var size: CGFloat = 11

    var body: some View {
        let parts = tool.components(separatedBy: " · ")
        HStack(spacing: 5) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                if i > 0 { Text("·") }
                if part == "Lima", let mark = BrandImages.image("lima-wordmark-\(scheme == .dark ? "dark" : "light")") {
                    // Lima's logo is its name: the wordmark stands in for the word.
                    Image(nsImage: mark).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(height: size * 0.85)
                } else {
                    if let b = Brands.forTool(part).first { BrandGlyph(brand: b, size: size + 1) }
                    Text(part).lineLimit(1)
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tool)
    }
}

enum BrandColor {
    /// The brand colour, unless it would nearly vanish on the tile (black marks in dark mode, pale ones in light).
    static func ink(_ hex: UInt32, dark: Bool, fallback: Color) -> Color {
        var r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        if dark && l < 0.03 { return fallback }
        if !dark && l > 0.6 { return fallback }
        if dark && l < 0.35 {
            // Deep brand colours lift towards white on a dark tile, keeping their hue.
            let k = 0.55 * (1 - l / 0.35)
            r += (1 - r) * k; g += (1 - g) * k; b += (1 - b) * k
        }
        return Color(.sRGB, red: r, green: g, blue: b)
    }
}

// MARK: - Which mark an entry shows

extension Entry {
    /// The mark for this row: the app, image, program or OS it is.
    @MainActor func brand(services: [VMService] = []) -> Brand? {
        switch payload {
        case .container(let c): return Brands.forContainer(name: c.name, image: c.image)
        case .project(let name, let cs):
            // A Compose project: its own name, else the brand most of its containers share.
            if let b = Brands.match(name) { return b }
            let marks = cs.compactMap { Brands.forContainer(name: $0.name, image: $0.image)?.id }
            let common = Dictionary(grouping: marks, by: { $0 }).max { $0.value.count < $1.value.count }
            return common.flatMap { $0.value.count * 2 > cs.count ? Brands.brand($0.key) : nil }
        case .image(let i): return Brands.forImage(i.reference)
        case .volume(let v): return Brands.match(v.name)
        case .network(let n): return Brands.match(n.name)
        case .vm(let v):
            let main = services.first { $0.vm == v.name && !LimaParser.isStock($0.unit) }
            return Brands.forVM(name: v.name, osName: v.osName, managedBy: v.managedBy, mainUnit: main?.unit)
                ?? Brands.brand("lima")
        case .disk: return Brands.brand("lima")
        case .osImage(let i): return Brands.match(i.name)
        case .service(let s): return Brands.forUnit(s.unit)
        case .job(let j): return Brands.forJob(label: j.label)
        case .port(let p): return Brands.match(p.command)
        case .check(let c): return Brands.match(c.name)
        default: return nil
        }
    }
}
