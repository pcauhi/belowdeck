import Foundation

/// Parses the `host` section: `ioreg`, `top`, `sysctl hw.memsize`, `memory_pressure -Q` and `df -k`.
public enum HostParser {
    public static func metrics(_ text: String) -> HostMetrics {
        var m = HostMetrics()
        for line in text.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("\"Device Utilization %\"="), let v = l.split(separator: "=").last.flatMap({ Double($0) }) {
                m.gpu = max(m.gpu ?? 0, v)   // two GPUs: the busier one
            } else if l.hasPrefix("CPU usage:"), let idle = percent(before: "% idle", in: l) {
                m.cpu = max(0, 100 - idle)   // the last sample wins: top's first one is since boot
            } else if l.hasPrefix("System-wide memory free percentage:") {
                // The number before the % sign, and only if it can be a percentage.
                m.memFreePercent = l.split(separator: " ").last.flatMap { Int($0.dropLast($0.hasSuffix("%") ? 1 : 0)) }
                    .flatMap { (0...100).contains($0) ? $0 : nil }
            } else if !l.isEmpty, l.allSatisfy(\.isNumber) {
                m.memTotal = Int64(l)
            } else if l.hasSuffix("/System/Volumes/Data") {
                let f = l.split(separator: " ")
                if f.count >= 6, let used = Int64(f[2]), let free = Int64(f[3]) {
                    // A broken or hostile machine can send any number; one too big to be a disk is ignored.
                    let (u, a) = used.multipliedReportingOverflow(by: 1024), (n, b) = free.multipliedReportingOverflow(by: 1024)
                    if !a, !b, used >= 0, free >= 0 { m.diskUsed = u; m.diskFree = n }
                }
            }
        }
        return m
    }

    private static func percent(before marker: String, in line: String) -> Double? {
        guard let end = line.range(of: marker) else { return nil }
        return line[..<end.lowerBound].split(separator: " ").last.flatMap { Double($0) }
    }
}
