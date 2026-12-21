import Foundation

public enum Bytes {
    /// Parses Docker's sizes: "375MiB", "1.5GiB", "44MB", "1.31kB", "126B", "528KiB". Returns nil for "N/A".
    public static func parse(_ raw: String) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s != "N/A", s != "--" else { return nil }
        var number = ""
        var unit = ""
        for ch in s {
            if (ch.isNumber || ch == ".") && unit.isEmpty { number.append(ch) } else if !ch.isWhitespace { unit.append(ch) }
        }
        guard let value = Double(number) else { return nil }
        let mult: Double
        switch unit.lowercased() {
        case "", "b": mult = 1
        case "kb": mult = 1_000
        case "mb": mult = 1_000_000
        case "gb": mult = 1_000_000_000
        case "tb": mult = 1_000_000_000_000
        case "kib", "k": mult = 1_024
        case "mib", "m": mult = 1_048_576
        case "gib", "g": mult = 1_073_741_824
        case "tib", "t": mult = 1_099_511_627_776
        default: return nil
        }
        return Int64((value * mult).rounded())
    }

    /// "44MB / 112MB" → (44 MB, 112 MB).
    public static func pair(_ raw: String) -> (Int64, Int64) {
        let parts = raw.components(separatedBy: "/")
        guard parts.count == 2 else { return (0, 0) }
        return (parse(parts[0]) ?? 0, parse(parts[1]) ?? 0)
    }

    /// Binary units, the way macOS and Lima show memory: "8 GiB", "612 MiB".
    public static func format(_ bytes: Int64) -> String {
        let units = ["B", "KiB", "MiB", "GiB", "TiB"]
        var v = Double(bytes)
        var i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        if i == 0 { return "\(bytes) B" }
        let s = v >= 100 || v.rounded() == v ? String(format: "%.0f", v) : String(format: "%.1f", v)
        return "\(s) \(units[i])"
    }

    /// Per-second rates: "12.4 KB/s".
    public static func rate(_ bytesPerSecond: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var v = max(0, bytesPerSecond)
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        return i == 0 ? String(format: "%.0f %@", v, units[i]) : String(format: "%.1f %@", v, units[i])
    }
}
