import BelowdeckCore
import SwiftUI

/// The Mac's own CPU, GPU, memory and storage, at the top of its card.
struct HostMetricsView: View {
    @Environment(\.colorScheme) private var scheme
    var host: HostMetrics?
    var history: HostHistory?
    var warning: HostWarning?

    var body: some View {
        let t = Theme(scheme)
        Group {
            if let host {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    GridRow {
                        figure("CPU", percent(host.cpu), history?.cpu ?? [])
                        figure("GPU", percent(host.gpu), history?.gpu ?? [])
                    }
                    GridRow {
                        figure("Memory", host.memUsedPercent.map { "\($0)%" }, history?.mem ?? [],
                               alert: warning?.memory == true ? "Memory is running short" : nil)
                        figure("Disk", disk(host), [], alert: host.diskFull ? "Disk is almost full" : nil)
                    }
                }
            } else {
                Text("Mac figures not available").foregroundStyle(t.fg2)
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, PanelGrid.text).padding(.trailing, PanelGrid.pad).padding(.bottom, 6)
    }

    private func percent(_ v: Double?) -> String? { v.map { "\(Int($0.rounded()))%" } }

    private func disk(_ h: HostMetrics) -> String? {
        guard let used = h.diskUsedPercent, let free = h.diskFree else { return nil }
        return "\(used)% · \(free / 1_000_000_000) GB free"
    }

    private func figure(_ name: String, _ value: String?, _ values: [Double], alert: String? = nil) -> some View {
        let t = Theme(scheme)
        return HStack(spacing: 5) {
            Text(name).foregroundStyle(t.fg2)
            Text(value ?? "unavailable").fontWeight(.medium)
                .foregroundStyle(alert != nil ? t.redText : value == nil ? t.fg2 : t.fg)
                .lineLimit(1).fixedSize()
            if value != nil, Sparkline.worthShowing(values) {
                Sparkline(values: values, color: alert != nil ? t.red : t.blue)
            }
        }
        .frame(height: 18)
        .help(alert ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue([value ?? "unavailable", alert].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Load, memory and disk graphs for a server that reports about itself, at the top of its card.
struct ServerMetricsView: View {
    @Environment(\.colorScheme) private var scheme
    var figures: ServerFigures

    var body: some View {
        let t = Theme(scheme)
        Group {
            if figures.graphs.isEmpty {
                Text("Server figures not available").foregroundStyle(t.fg2)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(figures.graphs) { graph($0) }
                    }
                    Text(figures.source).font(.system(size: 10)).foregroundStyle(t.fg2).lineLimit(1)
                }
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PanelGrid.pad).padding(.bottom, 8)
    }

    private func graph(_ g: ServerFigures.Graph) -> some View {
        let t = Theme(scheme)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(g.name).foregroundStyle(t.fg2)
                Spacer(minLength: 2)
                Text(g.value ?? "unavailable").fontWeight(.medium)
                    .foregroundStyle(g.alert ? t.redText : g.value == nil ? t.fg2 : t.fg)
            }
            .lineLimit(1)
            Sparkline(values: g.points, color: g.alert ? t.red : t.blue, top: g.top, width: nil, height: 26)
                .overlay(alignment: .bottom) { t.line.frame(height: 1) }
            Text(g.detail).font(.system(size: 10)).foregroundStyle(t.fg2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(g.name)
        .accessibilityValue([g.value ?? "unavailable", g.detail, g.alert ? "almost full" : ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
    }
}
