import BelowdeckCore
import SwiftUI

/// Colours from the design, for light and dark.
struct Theme {
    let dark: Bool

    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    private func c(_ d: UInt32, _ l: UInt32, _ da: Double = 1, _ la: Double = 1) -> Color {
        let v = dark ? d : l
        return Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                     blue: Double(v & 0xFF) / 255, opacity: dark ? da : la)
    }

    var fg: Color { c(0xF5F5F7, 0x1D1D1F) }
    var fg2: Color { c(0xEBEBF5, 0x3C3C43, 0.68, 0.82) }
    var card: Color { c(0xFFFFFF, 0xFFFFFF, 0.06, 0.62) }
    var side: Color { c(0xFFFFFF, 0xFFFFFF, 0.05, 0.5) }
    var chip: Color { c(0xFFFFFF, 0x000000, 0.09, 0.05) }
    var edge: Color { c(0xFFFFFF, 0xFFFFFF, 0.22, 0.95) }
    var ring: Color { c(0xFFFFFF, 0x000000, 0.10, 0.08) }
    var line: Color { c(0xFFFFFF, 0x000000, 0.08, 0.07) }
    var sel: Color { c(0xFFFFFF, 0xFFFFFF, 0.12, 0.95) }
    var selSide: Color { c(0x64D2FF, 0x0071E3, 0.18, 0.13) }
    var selFg: Color { c(0x9EDCFF, 0x0058B0) }
    var accent: Color { c(0x64D2FF, 0x0071E3) }
    var tileHi: Color { c(0x64D2FF, 0x0071E3, 0.16, 0.10) }
    /// The neutral tile behind a brand mark.
    var tileFill: Color { c(0xFFFFFF, 0xFFFFFF, 0.09, 1) }
    var tileRing: Color { c(0xFFFFFF, 0x000000, 0.10, 0.09) }
    var tab: Color { c(0xFFFFFF, 0xFFFFFF, 0.16, 1) }
    var logBG: Color { c(0x000000, 0x1C1C22, 0.32, 0.92) }
    var logFG: Color { Color(.sRGB, red: 0.9, green: 0.9, blue: 0.92) }

    var green: Color { c(0x30D158, 0x248A3D) }
    var greenText: Color { c(0x6EE28E, 0x1E7A35) }
    var greenBG: Color { c(0x30D158, 0x248A3D, 0.18, 0.12) }
    var orange: Color { c(0xFF9F0A, 0xC93400) }
    var orangeText: Color { c(0xFFB340, 0xB25000) }
    var orangeBG: Color { c(0xFF9F0A, 0xFF9F0A, 0.2, 0.14) }
    var red: Color { c(0xFF453A, 0xD70015) }
    var redText: Color { c(0xFF8A80, 0xB3001B) }
    var redBG: Color { c(0xFF453A, 0xD70015, 0.2, 0.09) }
    var grey: Color { Color(.sRGB, red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255) }
    var greyBG: Color { c(0x8E8E93, 0x8E8E93, 0.2, 0.14) }

    var blue: Color { c(0x64D2FF, 0x0071E3) }
    var purple: Color { c(0xBF5AF2, 0x8944AB) }
    var teal: Color { c(0x40C8E0, 0x0E7C8B) }

    func dot(_ s: Status) -> Color {
        switch s {
        case .ok: return green
        case .degraded: return orange
        case .down: return red
        case .idle, .unknown: return grey
        }
    }

    func text(_ s: Status) -> Color {
        switch s {
        case .ok: return greenText
        case .degraded: return orangeText
        case .down: return redText
        case .idle, .unknown: return fg2
        }
    }

    func pill(_ s: Status) -> Color {
        switch s {
        case .ok: return greenBG
        case .degraded: return orangeBG
        case .down: return redBG
        case .idle, .unknown: return greyBG
        }
    }
}

/// A status dot with a soft halo.
struct StatusDot: View {
    @Environment(\.colorScheme) private var scheme
    var status: Status
    var size: CGFloat = 8

    var body: some View {
        let t = Theme(scheme)
        Circle()
            .fill(t.dot(status))
            .frame(width: size, height: size)
            .background(Circle().fill(t.dot(status).opacity(0.22)).frame(width: size + 6, height: size + 6))
            .accessibilityLabel(status.label)
    }
}

/// "Running" with a dot, in a tinted capsule.
struct StatePill: View {
    @Environment(\.colorScheme) private var scheme
    var status: Status
    var text: String? = nil

    var body: some View {
        let t = Theme(scheme)
        HStack(spacing: 6) {
            Circle().fill(t.dot(status)).frame(width: 7, height: 7)
            Text(text ?? status.label).lineLimit(1)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(t.text(status))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(t.pill(status), in: Capsule())
        .fixedSize()
    }
}

/// A small lock pill: "View only", "Read only".
struct LockPill: View {
    @Environment(\.colorScheme) private var scheme
    var text: String

    var body: some View {
        let t = Theme(scheme)
        HStack(spacing: 3) {
            Image(systemName: "lock.fill").font(.system(size: 7.5, weight: .semibold))
            Text(text).lineLimit(1)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(t.fg2)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(t.chip, in: Capsule())
        .fixedSize()
    }
}

/// Round 30 pt icon button, as in the panel header.
struct CircleButton: View {
    var symbol: String
    var help: String
    var size: CGFloat = 30
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(GlassChipStyle(shape: .circle))
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Capsule buttons for actions: plain, or red for destructive ones.
struct CapsuleButton: View {
    var title: String
    var symbol: String? = nil
    var danger = false
    var height: CGFloat = 30
    var help: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).accessibilityHidden(true) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: height)
        }
        .buttonStyle(GlassChipStyle(shape: .capsule, danger: danger))
        .fixedSize()
        .help(help ?? title)
    }
}
