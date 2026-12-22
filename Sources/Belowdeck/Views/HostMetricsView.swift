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
