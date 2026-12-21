import Foundation

/// Builds the one shell script a poll runs, and splits its output back into sections.
///
/// Every command here only reads. Each section is wrapped in markers so one failing command
/// never hides the others:
///
///     @@bd:begin docker.ps
///     …output…
///     @@bd:end docker.ps 0
public enum Script {
    public struct Options: Sendable, Equatable {
        public var sources: Set<Config.Source>
        /// Volumes, images, networks, builds, Lima disks and images: slower to change, read less often.
        public var extras: Bool
        /// systemd units and usage inside each running VM.
        public var insideVMs: Bool
        /// Units to watch per VM; a VM not listed gets its running and failed services.
        public var units: [String: [String]]

        public init(sources: Set<Config.Source> = Set(Config.Source.allCases), extras: Bool = true, insideVMs: Bool = true,
                    units: [String: [String]] = [:]) {
            self.sources = sources; self.extras = extras; self.insideVMs = insideVMs; self.units = units
        }
    }

    /// Tools live in Homebrew and app folders that a GUI app or a plain ssh session doesn't have on PATH.
    public static let path = "export PATH=\"/opt/homebrew/bin:/usr/local/bin:$HOME/.orbstack/bin:$HOME/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH\""

    static func section(_ name: String, _ body: String) -> String {
        """
        echo '@@bd:begin \(name)'
        ( \(body) ) 2>&1
        echo "@@bd:end \(name) $?"
        """
    }

    static let dockerJSON = "--format '{{json .}}'"

    public static func poll(_ o: Options) -> String {
        var s = [path, "export LC_ALL=C"]
        if o.sources.contains(.docker) {
            s.append(section("docker.ps", "command -v docker >/dev/null 2>&1 || exit 127; docker ps -a \(dockerJSON)"))
            // The rest only makes sense when the daemon answers (Colima or OrbStack started).
            s.append("""
            if command -v docker >/dev/null 2>&1 && docker info --format '{{.ServerVersion}}' >/dev/null 2>&1; then
            \(section("docker.context", "docker context show"))
            \(section("docker.stats", "docker stats --no-stream \(dockerJSON)"))
            """)
            if o.extras {
                s.append(section("docker.volumes", "docker volume ls \(dockerJSON)"))
                s.append(section("docker.images", "docker image ls \(dockerJSON)"))
                s.append(section("docker.networks", "docker network ls \(dockerJSON)"))
                s.append(section("docker.builds", "docker buildx history ls --format json 2>/dev/null || true"))
            }
            s.append("fi")
        }
        if o.sources.contains(.lima) {
            s.append(section("lima.list", "command -v limactl >/dev/null 2>&1 || exit 127; limactl list --json 2>/dev/null"))
            // Colima runs its Docker VM under its own Lima home.
            s.append(section("lima.colima", "[ -d \"$HOME/.colima/_lima\" ] || exit 0; LIMA_HOME=\"$HOME/.colima/_lima\" limactl list --json 2>/dev/null"))
            if o.extras {
                s.append(section("lima.disks", "command -v limactl >/dev/null 2>&1 || exit 127; limactl disk ls --json 2>/dev/null"))
                s.append(section("lima.images", """
                for d in "$HOME"/Library/Caches/lima/download/by-url-sha256/*/; do [ -f "$d/url" ] || continue; \
                printf '%s\\t%s\\t%s\\n' "$(cat "$d/url")" "$(stat -f %z "$d/data" 2>/dev/null || echo 0)" "$(cat "$d/time" 2>/dev/null)"; done
                """))
            }
            if o.insideVMs {
                s.append(insideVMs(units: o.units))
            }
        }
        if o.sources.contains(.launchd) {
            s.append(section("launchd.list", "launchctl list"))
            s.append(section("launchd.disabled", "launchctl print-disabled gui/$(id -u)"))
        }
        if o.sources.contains(.ports) {
            s.append(section("ports", "lsof -nP -iTCP -sTCP:LISTEN"))
        }
        s.append(section("host", host))
        return s.joined(separator: "\n") + "\n"
    }

    /// The Mac itself: GPU, CPU, memory and the data volume. None of these need a password.
    static let host = [
        "ioreg -r -d 1 -c IOAccelerator | grep -o '\"Device Utilization %\"=[0-9]*'",
        "top -l 2 -n 0 -s 1 | grep 'CPU usage'",
        "sysctl -n hw.memsize",
        "memory_pressure -Q",
        "df -k /System/Volumes/Data",
    ].joined(separator: "; ")

    /// The read-only probe run inside each running VM: services, then load, memory and disk.
    static func inside(units: [String]) -> String {
        let props = "Id,Description,LoadState,ActiveState,SubState,MainPID,NRestarts,MemoryCurrent,ActiveEnterTimestamp"
        let pick = units.isEmpty
            ? "u=$(systemctl list-units --type=service --state=running,failed --no-legend --plain 2>/dev/null | awk '{print $1}')"
            : "u=\(shellQuote(units.joined(separator: " ")))"
        return "\(pick); [ -n \"$u\" ] && systemctl show $u -p \(props) --no-pager; echo @@bd:usage; cat /proc/loadavg; free -b; df -B1 /"
    }

    static func insideVMs(units: [String: [String]]) -> String {
        var cases = ""
        for (vm, list) in units.sorted(by: { $0.key < $1.key }) {
            cases += "  \(shellQuote(vm))) probe=\(shellQuote(inside(units: list)));;\n"
        }
        cases += "  *) probe=\(shellQuote(inside(units: [])));;\n"
        return """
        if command -v limactl >/dev/null 2>&1; then
        for vm in $(limactl list --format '{{.Name}}={{.Status}}' 2>/dev/null | grep '=Running$' | sed 's/=Running$//'); do
        case "$vm" in
        \(cases)esac
        echo "@@bd:begin lima.inside $vm"
        ( limactl shell --workdir / "$vm" -- sh -c "$probe" ) 2>&1 </dev/null
        echo "@@bd:end lima.inside $? $vm"
        done
        fi
        """
    }

    // MARK: Output

    public struct Section: Sendable, Equatable {
        public var name: String
        /// For per-VM sections, the VM name.
        public var argument: String?
        public var output: String
        public var status: Int32
    }

    public static func sections(_ text: String) -> [Section] {
        var out: [Section] = []
        var current: (name: String, arg: String?, lines: [Substring])?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("@@bd:begin ") {
                let f = line.dropFirst(11).split(separator: " ", maxSplits: 1).map(String.init)
                current = (f[0], f.count > 1 ? f[1] : nil, [])
            } else if line.hasPrefix("@@bd:end "), let c = current {
                let f = line.dropFirst(9).split(separator: " ").map(String.init)
                let status = f.count > 1 ? Int32(f[1]) ?? 1 : 1
                out.append(Section(name: c.name, argument: c.arg, output: c.lines.joined(separator: "\n"), status: status))
                current = nil
            } else if current != nil {
                current!.lines.append(line)
            }
        }
        return out
    }
}
