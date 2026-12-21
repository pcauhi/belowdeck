import Foundation

/// Parses `docker … --format '{{json .}}'` output: one JSON object per line.
public enum DockerParser {
    static func jsonLines(_ text: String) -> [[String: Any]] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return obj
        }
    }

    static func str(_ o: [String: Any], _ k: String) -> String {
        if let s = o[k] as? String { return s }
        if let n = o[k] as? NSNumber { return n.stringValue }
        return ""
    }

    /// "a=1,b=2" → ["a": "1", "b": "2"]
    static func labels(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        for pair in raw.split(separator: ",") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let k = kv.first else { continue }
            out[String(k)] = kv.count > 1 ? String(kv[1]) : ""
        }
        return out
    }

    /// "127.0.0.1:8000->8000/tcp, [::]:8080->80/tcp, 3128/tcp"
    public static func ports(_ raw: String) -> [PortMapping] {
        var out: [PortMapping] = []
        for part in raw.components(separatedBy: ", ") {
            let p = part.trimmingCharacters(in: .whitespaces)
            guard !p.isEmpty else { continue }
            let (spec, proto) = p.splitOnce("/") ?? (p, "tcp")
            if let (host, inner) = spec.splitOnce("->") {
                let (ip, hostPort) = host.lastSplit(":") ?? ("", host)
                let m = PortMapping(hostIP: ip.isEmpty ? nil : ip, hostPort: firstPort(hostPort),
                                    containerPort: firstPort(inner) ?? 0, proto: proto)
                // Docker lists IPv4 and IPv6 bindings separately; keep one per host port.
                if !out.contains(where: { $0.hostPort == m.hostPort && $0.containerPort == m.containerPort && $0.proto == m.proto }) {
                    out.append(m)
                }
            } else if let port = firstPort(spec) {
                out.append(PortMapping(containerPort: port, proto: proto))
            }
        }
        return out
    }

    /// "5000-5001" → 5000
    private static func firstPort(_ s: String) -> Int? {
        Int(s.split(separator: "-").first.map(String.init) ?? s)
    }

    public static func containers(_ text: String) -> [Container] {
        jsonLines(text).map { o in
            let l = labels(str(o, "Labels"))
            let health = str(o, "HealthStatus")
            let status = str(o, "Status")
            // Older Docker versions have no HealthStatus field; read it from the status text.
            var h: String? = ["healthy", "unhealthy", "starting"].contains(health) ? health : nil
            if health.isEmpty {
                if status.contains("(healthy)") { h = "healthy" }
                else if status.contains("(unhealthy)") { h = "unhealthy" }
                else if status.contains("(health: starting)") { h = "starting" }
            }
            return Container(
                id: str(o, "ID"),
                name: str(o, "Names"),
                image: str(o, "Image"),
                state: str(o, "State").lowercased(),
                statusText: status,
                health: h,
                ports: ports(str(o, "Ports")),
                project: l["com.docker.compose.project"],
                service: l["com.docker.compose.service"],
                createdAt: str(o, "CreatedAt"),
                runningFor: str(o, "RunningFor"),
                command: str(o, "Command").trimmingCharacters(in: CharacterSet(charactersIn: "\"")),
                networks: str(o, "Networks").split(separator: ",").map(String.init),
                mounts: str(o, "Mounts").split(separator: ",").map(String.init),
                size: str(o, "Size")
            )
        }
    }

    public static func stats(_ text: String) -> [String: ContainerStats] {
        var out: [String: ContainerStats] = [:]
        for o in jsonLines(text) {
            let name = str(o, "Name")
            guard !name.isEmpty, name != "--" else { continue }
            let mem = Bytes.pair(str(o, "MemUsage"))
            let net = Bytes.pair(str(o, "NetIO"))
            let block = Bytes.pair(str(o, "BlockIO"))
            out[name] = ContainerStats(
                name: name,
                cpuPercent: Double(str(o, "CPUPerc").replacingOccurrences(of: "%", with: "")) ?? 0,
                memUsed: mem.0, memLimit: mem.1, netIn: net.0, netOut: net.1,
                blockRead: block.0, blockWrite: block.1, pids: Int(str(o, "PIDs")) ?? 0
            )
        }
        return out
    }

    public static func volumes(_ text: String) -> [Volume] {
        jsonLines(text).map { o in
            let l = labels(str(o, "Labels"))
            let size = str(o, "Size")
            return Volume(name: str(o, "Name"), driver: str(o, "Driver"), mountpoint: str(o, "Mountpoint"),
                          project: l["com.docker.compose.project"], anonymous: l["com.docker.volume.anonymous"] != nil,
                          size: size == "N/A" || size.isEmpty ? nil : size)
        }
    }

    public static func images(_ text: String) -> [DockerImage] {
        jsonLines(text).map { o in
            DockerImage(id: str(o, "ID"), repository: str(o, "Repository"), tag: str(o, "Tag"),
                        size: Bytes.parse(str(o, "Size")) ?? 0, created: str(o, "CreatedSince"),
                        containers: Int(str(o, "Containers")))
        }
    }

    public static func networks(_ text: String) -> [DockerNetwork] {
        jsonLines(text).map { o in
            DockerNetwork(id: str(o, "ID"), name: str(o, "Name"), driver: str(o, "Driver"), scope: str(o, "Scope"),
                          internal: str(o, "Internal") == "true", created: str(o, "CreatedAt"))
        }
    }

    /// `docker buildx history ls --format json`
    public static func builds(_ text: String) -> [Build] {
        jsonLines(text).map { o in
            Build(name: str(o, "name"), ref: str(o, "ref"), status: str(o, "status"),
                  created: date(str(o, "created_at")), completed: date(str(o, "completed_at")),
                  totalSteps: Int(str(o, "total_steps")) ?? 0, cachedSteps: Int(str(o, "cached_steps")) ?? 0)
        }
    }

    /// RFC 3339 with up to nanoseconds, which ISO8601DateFormatter can't read directly.
    static func date(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        var t = s
        if let dot = t.firstIndex(of: "."), let end = t[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            t.removeSubrange(dot..<end)
        }
        var fraction = 0.0
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            fraction = Double("0" + s[dot..<end]) ?? 0
        }
        let f = ISO8601DateFormatter()
        return f.date(from: t)?.addingTimeInterval(fraction)
    }
}

extension String {
    func splitOnce(_ sep: String) -> (String, String)? {
        guard let r = range(of: sep) else { return nil }
        return (String(self[..<r.lowerBound]), String(self[r.upperBound...]))
    }

    func lastSplit(_ sep: String) -> (String, String)? {
        guard let r = range(of: sep, options: .backwards) else { return nil }
        return (String(self[..<r.lowerBound]), String(self[r.upperBound...]))
    }
}
