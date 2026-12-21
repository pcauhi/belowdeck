import Foundation

/// Parses Lima's output: `limactl list --json` (one object per line), `limactl disk ls --json`,
/// the image cache listing, and what we read inside a VM.
public enum LimaParser {
    public static func instances(_ text: String) -> [VM] {
        DockerParser.jsonLines(text).map { o in
            let cfg = o["config"] as? [String: Any] ?? [:]
            let arch = DockerParser.str(o, "arch")
            let images = cfg["images"] as? [[String: Any]] ?? []
            let image = images.first { ($0["arch"] as? String) == arch } ?? images.first
            let mounts = (cfg["mounts"] as? [[String: Any]] ?? []).compactMap { $0["location"] as? String }
            let forwards = (cfg["portForwards"] as? [[String: Any]] ?? []).compactMap { pf -> String? in
                if pf["ignore"] as? Bool == true { return nil }
                let guestPort = pf["guestPort"].map { "\($0)" } ?? "?"
                let hostPort = pf["hostPort"].map { "\($0)" } ?? guestPort
                return hostPort == guestPort ? guestPort : "\(hostPort) → \(guestPort)"
            }
            let net = cfg["networkOpts"] as? [String: Any]
            return VM(
                name: DockerParser.str(o, "name"),
                state: DockerParser.str(o, "status"),
                vmType: DockerParser.str(o, "vmType"),
                arch: arch,
                cpus: (o["cpus"] as? NSNumber)?.intValue ?? 0,
                memory: (o["memory"] as? NSNumber)?.int64Value ?? 0,
                disk: (o["disk"] as? NSNumber)?.int64Value ?? 0,
                dir: DockerParser.str(o, "dir"),
                image: image?["location"] as? String,
                sshPort: (o["sshLocalPort"] as? NSNumber)?.intValue,
                mounts: mounts,
                portForwards: forwards,
                plain: cfg["plain"] as? Bool ?? false,
                hostLoopback: net?["hostLoopback"] as? Bool
            )
        }
    }

    /// `limactl disk ls --json`
    public static func disks(_ text: String) -> [VMDisk] {
        DockerParser.jsonLines(text).map { o in
            let instance = DockerParser.str(o, "instance")
            return VMDisk(name: DockerParser.str(o, "name"), size: (o["size"] as? NSNumber)?.int64Value ?? 0,
                          format: DockerParser.str(o, "format"), instance: instance.isEmpty ? nil : instance,
                          dir: DockerParser.str(o, "dir"))
        }
    }

    /// Our own listing of `~/Library/Caches/lima/download/by-url-sha256/*`: url, size, Last-Modified, tab separated.
    public static func cachedImages(_ text: String) -> [LimaImage] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 2, f[0].hasPrefix("http") || f[0].hasPrefix("file") else { return nil }
            // Lima caches more than OS images (nerdctl archives, guest agents); keep disk images only.
            let lower = f[0].lowercased()
            guard [".img", ".qcow2", ".iso", ".raw", ".vhd", ".xz", ".zst"].contains(where: { lower.hasSuffix($0) }),
                  !lower.contains("nerdctl") else { return nil }
            return LimaImage(url: f[0], size: Int64(f[1]) ?? 0, lastModified: f.count > 2 ? f[2] : "")
        }
    }

    /// `systemctl show <units> -p …`: blocks of key=value, separated by blank lines.
    public static func services(_ text: String, vm: String) -> [VMService] {
        var blocks: [[String: String]] = []
        var cur: [String: String] = [:]
        for line in text.components(separatedBy: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.isEmpty {
                if !cur.isEmpty { blocks.append(cur); cur = [:] }
                continue
            }
            guard let (k, v) = l.splitOnce("=") else { continue }
            if k == "Id", cur["Id"] != nil { blocks.append(cur); cur = [:] }
            cur[k] = v
        }
        if !cur.isEmpty { blocks.append(cur) }
        return blocks.compactMap { b in
            guard let id = b["Id"], let active = b["ActiveState"] else { return nil }
            // LoadState=not-found means the configured unit doesn't exist in this VM.
            if b["LoadState"] == "not-found" { return nil }
            let pid = Int(b["MainPID"] ?? "") ?? 0
            let mem = UInt64(b["MemoryCurrent"] ?? "")
            return VMService(
                vm: vm, unit: id, description: b["Description"] ?? "", activeState: active, subState: b["SubState"] ?? "",
                mainPID: pid > 0 ? pid : nil, restarts: Int(b["NRestarts"] ?? "") ?? 0,
                // systemd prints 2^64-1 ("[not set]") when memory accounting is off.
                memory: mem.flatMap { $0 < UInt64(Int64.max) ? Int64($0) : nil },
                since: b["ActiveEnterTimestamp"].flatMap { $0.isEmpty ? nil : $0 },
                note: b["Note"].flatMap { $0.isEmpty ? nil : $0 }
            )
        }
    }

    /// Stock Ubuntu/Debian services that every VM has; hidden unless asked for by name.
    public static let stockUnits: [String] = [
        "cron.service", "dbus.service", "getty@*", "serial-getty@*", "ModemManager.service", "multipathd.service",
        "polkit.service", "rsyslog.service", "ssh.service", "systemd-*", "udisks2.service", "unattended-upgrades.service",
        "user@*", "snapd.service", "networkd-dispatcher.service", "irqbalance.service", "lima-guestagent.service",
        "containerd.service", "buildkit.service", "chrony.service", "qemu-guest-agent.service", "packagekit.service",
        "fwupd.service", "upower.service", "accounts-daemon.service", "lvm2-*", "blk-availability.service",
    ]

    public static func isStock(_ unit: String) -> Bool { stockUnits.contains { Glob.matches($0, unit) } }

    /// `cat /proc/loadavg; free -b; df -B1 /`
    public static func usage(_ text: String) -> VMUsage? {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard let first = lines.first, let load = Double(first.split(separator: " ").first ?? "") else { return nil }
        var memTotal: Int64 = 0, memUsed: Int64 = 0, diskTotal: Int64 = 0, diskUsed: Int64 = 0
        for (i, line) in lines.enumerated() {
            let f = line.split(separator: " ", omittingEmptySubsequences: true)
            if f.first == "Mem:", f.count >= 3 {
                memTotal = Int64(f[1]) ?? 0
                memUsed = Int64(f[2]) ?? 0
            }
            if f.first == "Filesystem", i + 1 < lines.count {
                let d = lines[i + 1].split(separator: " ", omittingEmptySubsequences: true)
                if d.count >= 3 { diskTotal = Int64(d[1]) ?? 0; diskUsed = Int64(d[2]) ?? 0 }
            }
        }
        return VMUsage(load1: load, memTotal: memTotal, memUsed: memUsed, diskTotal: diskTotal, diskUsed: diskUsed)
    }

    /// `journalctl -o json`
    public static func journal(_ text: String) -> [LogLine] {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return DockerParser.jsonLines(text).enumerated().map { i, o in
            let usec = Double(DockerParser.str(o, "__REALTIME_TIMESTAMP")) ?? 0
            let prio = Int(DockerParser.str(o, "PRIORITY")) ?? 6
            var msg = o["MESSAGE"] as? String ?? ""
            // Binary messages come as arrays of bytes.
            if msg.isEmpty, let bytes = o["MESSAGE"] as? [UInt8] { msg = String(decoding: bytes, as: UTF8.self) }
            let level = prio <= 3 ? 3 : (prio == 4 ? 2 : (prio == 5 ? 1 : 0))
            return LogLine(id: i, time: f.string(from: Date(timeIntervalSince1970: usec / 1_000_000)), message: msg, level: level)
        }
    }
}
