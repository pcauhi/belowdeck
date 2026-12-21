import Foundation

/// Parses macOS tools: `launchctl list`, `launchctl print-disabled`, `launchctl print`, `lsof`.
public enum MacParser {
    /// `launchctl list`: "PID\tStatus\tLabel" rows; "-" for no PID.
    public static func launchctlList(_ text: String) -> [Job] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3, f[0] != "PID" else { return nil }
            return Job(label: f[2], pid: Int(f[0]), lastExit: Int(f[1]) ?? 0)
        }
    }

    /// `launchctl print-disabled gui/<uid>`: `"label" => disabled` (or `=> true` on older macOS).
    public static func disabled(_ text: String) -> [String: Bool] {
        var out: [String: Bool] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("\""), let (k, v) = l.splitOnce("=>") else { continue }
            let label = k.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let value = v.trimmingCharacters(in: .whitespaces)
            out[label] = value == "disabled" || value == "true"
        }
        return out
    }

    /// The interesting lines of `launchctl print gui/<uid>/<label>`.
    public struct JobDetail: Sendable, Hashable {
        public var path: String?
        public var program: String?
        public var stdoutPath: String?
        public var stderrPath: String?
        public var runs: Int?
        public var state: String?
        public var interval: String?
        public var keepAlive: Bool

        public init(path: String? = nil, program: String? = nil, stdoutPath: String? = nil, stderrPath: String? = nil,
                    runs: Int? = nil, state: String? = nil, interval: String? = nil, keepAlive: Bool = false) {
            self.path = path; self.program = program; self.stdoutPath = stdoutPath; self.stderrPath = stderrPath
            self.runs = runs; self.state = state; self.interval = interval; self.keepAlive = keepAlive
        }
    }

    public static func launchctlPrint(_ text: String) -> JobDetail {
        var d = JobDetail()
        var depth = 0
        for line in text.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            // Only read the top level of the job, not nested dictionaries such as endpoints or environment.
            if depth == 1, let (k, v) = l.splitOnce(" = ") {
                switch k {
                case "path": d.path = v
                case "program": d.program = v
                case "stdout path": d.stdoutPath = v
                case "stderr path": d.stderrPath = v
                case "runs": d.runs = Int(v)
                case "state": d.state = v
                case "run interval": d.interval = v
                default: break
                }
            }
            if depth == 1, l.hasPrefix("properties = "), l.contains("keepalive") { d.keepAlive = true }
            depth += l.filter { $0 == "{" }.count - l.filter { $0 == "}" }.count
        }
        return d
    }

    /// `lsof -nP -iTCP -sTCP:LISTEN`. IPv4 and IPv6 sockets of one process on one port become one row.
    public static func listening(_ text: String) -> [ListeningPort] {
        var out: [ListeningPort] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard f.count >= 9, f[0] != "COMMAND", let pid = Int(f[1]) else { continue }
            // NAME is the second to last field, before "(LISTEN)".
            let name = f.last == "(LISTEN)" ? f[f.count - 2] : f[f.count - 1]
            guard let (addr, portText) = name.lastSplit(":"), let port = Int(portText) else { continue }
            let ipv6 = f[4] == "IPv6"
            let address = addr == "*" ? "*" : addr
            let command = f[0].replacingOccurrences(of: "\\x20", with: " ")
            if let i = out.firstIndex(where: { $0.pid == pid && $0.port == port }) {
                // Prefer the wider binding when both a loopback and a wildcard exist.
                if address == "*" { out[i].address = "*" }
                continue
            }
            out.append(ListeningPort(command: command, pid: pid, user: f[2], address: address, port: port, ipv6: ipv6))
        }
        return out.sorted { $0.port < $1.port }
    }

    /// `docker logs --timestamps`: "2026-12-18T05:00:03.123456789Z message".
    public static func timestampedLogs(_ text: String) -> [LogLine] {
        let out = DateFormatter()
        out.dateFormat = "HH:mm:ss"
        return text.split(whereSeparator: \.isNewline).enumerated().map { i, line in
            let s = String(line)
            if let (ts, msg) = s.splitOnce(" "), ts.count >= 20, ts.contains("T"), let d = DockerParser.date(ts) {
                return LogLine(id: i, time: out.string(from: d), message: msg, level: level(of: msg))
            }
            return LogLine(id: i, time: "", message: s, level: level(of: s))
        }
    }

    /// Plain log lines (a launchd job's stdout file). Colours warnings and errors by their words.
    public static func plainLogs(_ text: String) -> [LogLine] {
        text.split(whereSeparator: \.isNewline).enumerated().map { i, line in
            LogLine(id: i, time: "", message: String(line), level: level(of: String(line)))
        }
    }

    static func level(of message: String) -> Int {
        let m = message.lowercased()
        if m.contains("error") || m.contains("fatal") || m.contains("panic") || m.contains("traceback") { return 3 }
        if m.contains("warn") { return 2 }
        return 0
    }
}
