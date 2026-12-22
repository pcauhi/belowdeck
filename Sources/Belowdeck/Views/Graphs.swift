import AppKit
import BelowdeckCore
import SwiftUI

/// A tiny area graph for list rows: a soft fill under the line, so it reads as a graph and not a stray stroke.
struct Sparkline: View {
    var values: [Double]
    var color: Color
    /// nil stretches the line between its own lowest and highest; a number draws it from zero up to that.
    var top: Double? = nil
    var width: CGFloat? = 40
    var height: CGFloat = 18

    /// Shown only with enough points and some movement; a flat or two-point line says nothing a number doesn't.
    static func worthShowing(_ v: [Double]) -> Bool {
        guard v.count >= 8, let lo = v.min(), let hi = v.max(), hi > 0 else { return false }
        return (hi - lo) / hi > 0.08
    }

    var body: some View {
        Canvas { ctx, size in
            let lo = top == nil ? values.min() ?? 0 : 0, hi = top ?? values.max() ?? 1
            let span = max(hi - lo, 0.0001)
            let n = values.count
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: size.width * CGFloat(i) / CGFloat(max(n - 1, 1)),
                        y: size.height - 1.5 - (size.height - 3) * CGFloat((values[i] - lo) / span))
            }
            var line = Path()
            for i in 0..<n { i == 0 ? line.move(to: pt(i)) : line.addLine(to: pt(i)) }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.28), color.opacity(0.02)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

/// An area graph with an optional dashed second series, as in the Stats tab.
struct AreaGraph: View {
    @Environment(\.colorScheme) private var scheme
    var values: [Double]
    var second: [Double] = []
    var color: Color
    var secondColor: Color = .orange
    /// Top of the scale once the data comes near it (e.g. a memory limit); see `Display.graphTop`.
    var ceiling: Double? = nil

    var body: some View {
        let t = Theme(scheme)
        GeometryReader { g in
            let top = Display.graphTop(values + second, ceiling: ceiling)
            ZStack {
                Path { p in
                    for f in [0.25, 0.5, 0.75] {
                        p.move(to: CGPoint(x: 0, y: g.size.height * f))
                        p.addLine(to: CGPoint(x: g.size.width, y: g.size.height * f))
                    }
                }
                .stroke(t.line, lineWidth: 1)
                if values.count > 1 {
                    area(values, top, g.size).fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.04)],
                                                                   startPoint: .top, endPoint: .bottom))
                    line(values, top, g.size).stroke(color, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
                if second.count > 1 {
                    line(second, top, g.size).stroke(secondColor, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round, dash: [3, 3]))
                }
                if values.count < 2 {
                    Text("Collecting…").font(.system(size: 11)).foregroundStyle(t.fg2)
                }
            }
        }
        .frame(height: 96)
        .accessibilityHidden(true)
    }

    private func point(_ i: Int, _ v: Double, _ n: Int, _ top: Double, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width * CGFloat(i) / CGFloat(max(n - 1, 1)), y: size.height * (1 - CGFloat(min(v / top, 1))))
    }

    private func line(_ v: [Double], _ top: Double, _ size: CGSize) -> Path {
        Path { p in
            for (i, x) in v.enumerated() {
                let pt = point(i, x, v.count, top, size)
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
        }
    }

    private func area(_ v: [Double], _ top: Double, _ size: CGSize) -> Path {
        var p = line(v, top, size)
        p.addLine(to: CGPoint(x: size.width, y: size.height))
        p.addLine(to: CGPoint(x: 0, y: size.height))
        p.closeSubpath()
        return p
    }
}

/// One graph card: label, sub, big value, graph.
struct GraphCard: View {
    @Environment(\.colorScheme) private var scheme
    var label: String
    var sub: String
    var value: String
    var values: [Double]
    var second: [Double] = []
    var color: Color
    var secondColor: Color = .orange
    var ceiling: Double? = nil

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.fg2)
                Spacer(minLength: 4)
                Text(sub).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1)
            }
            Text(value).font(.system(size: 22, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            AreaGraph(values: values, second: second, color: color, secondColor: secondColor, ceiling: ceiling)
                .padding(.top, 4)
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 10, trailing: 14))
        .card(16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(sub.isEmpty ? value : "\(value), \(sub)")
    }
}

/// The menu bar glyph: three stacked decks, with a red count or an orange triangle.
enum MenuBarImage {
    static func make(_ state: IconState) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setStroke()
            for y in [2.0, 7.0, 12.0] {
                let r = NSBezierPath(roundedRect: NSRect(x: 2.7, y: y + 0.2, width: 12.6, height: 3.6), xRadius: 1.5, yRadius: 1.5)
                r.lineWidth = 1.4
                r.stroke()
            }
            switch state {
            case .good:
                break
            case .down(let n):
                // Punch a gap around the badge so it reads on any menu bar.
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: 11, y: -1, width: 12, height: 12)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: NSRect(x: 12, y: 0, width: 10, height: 10)).fill()
                let s = n > 9 ? "9+" : "\(n)"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: n > 9 ? 6.5 : 8, weight: .bold), .foregroundColor: NSColor.white,
                ]
                let ts = (s as NSString).size(withAttributes: attrs)
                (s as NSString).draw(at: NSPoint(x: 17 - ts.width / 2, y: 5 - ts.height / 2), withAttributes: attrs)
            case .needsYou:
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: 10.5, y: -1.5, width: 13, height: 12.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                let tri = NSBezierPath()
                tri.move(to: NSPoint(x: 17, y: 0.5))
                tri.line(to: NSPoint(x: 21.6, y: 9))
                tri.line(to: NSPoint(x: 12.4, y: 9))
                tri.close()
                NSColor.systemOrange.setFill()
                tri.fill()
                NSColor.black.setStroke()
                let bar = NSBezierPath()
                bar.move(to: NSPoint(x: 17, y: 3.4))
                bar.line(to: NSPoint(x: 17, y: 6))
                bar.lineWidth = 1.1
                bar.lineCapStyle = .round
                bar.stroke()
            }
            return true
        }
        // Template only when there's no colour, so the glyph follows the menu bar's light or dark look.
        img.isTemplate = state == .good
        if state != .good { return badgeOver(img) }
        return img
    }

    /// Glyph in label colour, then the badge drawn again on top in its own colours.
    private static func badgeOver(_ base: NSImage) -> NSImage {
        NSImage(size: base.size, flipped: false) { rect in
            // Glyph: a template copy tinted with the menu bar text colour.
            let glyph = NSImage(size: rect.size, flipped: false) { r in
                base.draw(in: r)
                NSColor.labelColor.set()
                r.fill(using: .sourceAtop)
                return true
            }
            glyph.draw(in: rect)
            // Badge: redraw just its area from the original.
            let badge = NSRect(x: 10.5, y: rect.height - 11.5, width: 13, height: 12.5)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: badge).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            base.draw(in: badge, from: badge, operation: .sourceOver, fraction: 1)
            return true
        }
    }
}
