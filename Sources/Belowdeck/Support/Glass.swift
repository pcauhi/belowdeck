import AppKit
import SwiftUI

/// Liquid Glass on macOS 26+, frosted material before that.
struct GlassBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat
    var tint: Color?
    var interactive = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency {
            // Reduce Transparency: a solid surface with a defined edge, no blur.
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .background((tint ?? .clear).opacity(0.18), in: shape)
                .overlay(shape.strokeBorder(Theme(scheme).ring, lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(glass, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .background((tint ?? .clear).opacity(0.18), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.12)))
        }
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint.opacity(0.35)) }
        if interactive { g = g.interactive() }
        return g
    }
}

extension View {
    func glass(_ radius: CGFloat = 16, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassBackground(radius: radius, tint: tint, interactive: interactive))
    }

    /// Groups glass shapes so they blend into each other on macOS 26+.
    @ViewBuilder func glassGroup(spacing: CGFloat = 10) -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }

    /// A quiet card: a thin fill with a bright top edge, as in the design. Used inside glass, where
    /// stacking more glass would look muddy.
    func card(_ radius: CGFloat = 16, fill: Color? = nil) -> some View {
        modifier(CardBackground(radius: radius, fill: fill))
    }
}

struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat
    var fill: Color?

    func body(content: Content) -> some View {
        let t = Theme(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill ?? t.card, in: shape)
            .overlay(shape.strokeBorder(t.ring, lineWidth: 0.5))
            .overlay(alignment: .top) {
                // The bright top edge that makes a card read as glass.
                shape.strokeBorder(
                    LinearGradient(colors: [t.edge, .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.12)),
                    lineWidth: 0.5)
            }
    }
}

/// Behind-window blur for windows we make ourselves (preview windows).
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

// MARK: - Buttons and hover

/// The shape of a glass chip button.
enum ChipShape {
    case capsule, circle, rounded(CGFloat)

    var shape: AnyShape {
        switch self {
        case .capsule: return AnyShape(Capsule())
        case .circle: return AnyShape(Circle())
        case .rounded(let r): return AnyShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        }
    }
}

/// A small glass button: real Liquid Glass on macOS 26+ (it reacts to the pointer and to presses), a quiet chip
/// before that. Brightens on hover, sinks a little on press, and keeps still with Reduce Motion.
struct GlassChipStyle: ButtonStyle {
    var shape: ChipShape = .capsule
    var danger = false

    func makeBody(configuration: Configuration) -> some View {
        GlassChip(label: configuration.label, pressed: configuration.isPressed, shape: shape, danger: danger)
    }
}

private struct GlassChip<Label: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hover = false
    let label: Label
    let pressed: Bool
    let shape: ChipShape
    let danger: Bool

    var body: some View {
        let t = Theme(scheme)
        let s = shape.shape
        label
            .foregroundStyle(danger ? t.redText : t.fg)
            .background {
                s.fill(Color.primary.opacity(pressed ? 0.12 : (hover ? 0.07 : 0)))
            }
            .modifier(ChipSurface(shape: s, danger: danger, solid: reduceTransparency))
            .contentShape(s)
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: pressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hover)
            .onHover { hover = $0 && enabled }
    }
}

private struct ChipSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: AnyShape
    let danger: Bool
    let solid: Bool

    func body(content: Content) -> some View {
        let t = Theme(scheme)
        if solid {
            content
                .background(danger ? t.redBG : t.chip, in: shape)
                .overlay(shape.stroke(t.ring, lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(danger ? Glass.regular.tint(t.red.opacity(0.22)).interactive() : Glass.regular.interactive(), in: shape)
        } else {
            content
                .background(danger ? t.redBG : t.chip, in: shape)
                .overlay(shape.stroke(LinearGradient(colors: [t.edge, .clear], startPoint: .top, endPoint: .center), lineWidth: 0.5))
        }
    }
}

/// A rounded hover wash for rows that are not selected.
struct HoverHighlight: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false
    var radius: CGFloat
    var active: Bool

    func body(content: Content) -> some View {
        content
            .background {
                if hover && !active {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme(scheme).chip.opacity(0.7))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover)
            .onHover { hover = $0 }
    }
}

extension View {
    func hoverHighlight(_ radius: CGFloat = 10, active: Bool = false) -> some View {
        modifier(HoverHighlight(radius: radius, active: active))
    }

    /// An animation that is dropped when Reduce Motion is on.
    func motion<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation?
    let value: V
    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}
