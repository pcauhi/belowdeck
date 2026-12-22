import Foundation

/// The graphs on the card of a server that reports about itself: its load, memory and disk, from the same
/// readings its Stats tab draws.
public struct ServerFigures: Sendable, Equatable {
    public struct Graph: Sendable, Equatable, Identifiable {
        public var id: String { name }
        public var name: String
        /// nil when the report didn't carry this figure; never shown as zero.
        public var value: String?
        public var detail: String
        public var points: [Double]
        /// The top of the scale. It is fixed, from zero, so a flat line still says how full something is.
        public var top: Double
        public var alert: Bool
    }

    /// Says whose figures these are: the VM's, which on a Mac with one VM are not the Mac's.
    public var source: String
    /// Empty until a first reading arrives.
    public var graphs: [Graph] = []

    public init(vm: VM, history: [VMUsage]) {
        source = "Inside the VM \(vm.name)"
        guard let now = history.last else { return }
        let cpus = max(vm.cpus, 1)
        let load = Graph(name: "Load", value: String(format: "%.2f", now.load1), detail: "\(cpus) CPU\(cpus == 1 ? "" : "s")",
                         points: history.map(\.load1), top: max(Double(cpus), history.map(\.load1).max() ?? 0), alert: false)

        let memory = Self.percent(now.memUsed, of: now.memTotal).map { Int($0.rounded()) }
        // Disk is rounded up, as `df` does, the same as a Mac's.
        let disk = HostMetrics(diskUsed: now.diskUsed, diskFree: now.diskTotal - now.diskUsed)
        let diskPercent = now.diskTotal > 0 ? disk.diskUsedPercent : nil
        graphs = [
            load,
            Graph(name: "Memory", value: memory.map { "\($0)%" },
                  detail: memory == nil ? "" : "\(Bytes.format(now.memUsed)) of \(Bytes.format(now.memTotal))",
                  points: history.compactMap { Self.percent($0.memUsed, of: $0.memTotal) }, top: 100, alert: (memory ?? 0) >= 90),
            Graph(name: "Disk", value: diskPercent.map { "\($0)%" },
                  detail: diskPercent == nil ? "" : "\(Bytes.format(now.diskTotal - now.diskUsed)) free",
                  points: history.compactMap { Self.percent($0.diskUsed, of: $0.diskTotal) }, top: 100,
                  alert: diskPercent != nil && disk.diskFull),
        ]
    }

    private static func percent(_ used: Int64, of total: Int64) -> Double? {
        total > 0 ? Double(used) * 100 / Double(total) : nil
    }
}
