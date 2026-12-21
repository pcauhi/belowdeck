import Foundation

// MARK: - Containers (Docker, Colima, OrbStack)

public struct PortMapping: Sendable, Hashable, Codable {
    public var hostIP: String?
    public var hostPort: Int?
    public var containerPort: Int
    public var proto: String

    public init(hostIP: String? = nil, hostPort: Int? = nil, containerPort: Int, proto: String = "tcp") {
        self.hostIP = hostIP
        self.hostPort = hostPort
        self.containerPort = containerPort
        self.proto = proto
    }

    /// "8025" for a published port, "8025 → 25" when they differ, "3128 (inside)" when not published.
    public var display: String {
        guard let hostPort else { return "\(containerPort) inside" }
        return hostPort == containerPort ? "\(hostPort)" : "\(hostPort) → \(containerPort)"
    }
}

public struct Container: Sendable, Hashable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var image: String
    /// running, exited, restarting, paused, created, dead
    public var state: String
    /// Docker's own words: "Up 2 days (healthy)", "Exited (137) 5 h ago".
    public var statusText: String
    /// healthy, unhealthy, starting, or nil when the image has no health check.
    public var health: String?
    public var ports: [PortMapping]
    public var project: String?
    public var service: String?
    public var createdAt: String
    public var runningFor: String
    public var command: String
    public var networks: [String]
    public var mounts: [String]
    public var size: String

    public init(id: String, name: String, image: String, state: String, statusText: String, health: String? = nil,
                ports: [PortMapping] = [], project: String? = nil, service: String? = nil, createdAt: String = "",
                runningFor: String = "", command: String = "", networks: [String] = [], mounts: [String] = [], size: String = "") {
        self.id = id; self.name = name; self.image = image; self.state = state; self.statusText = statusText
        self.health = health; self.ports = ports; self.project = project; self.service = service
        self.createdAt = createdAt; self.runningFor = runningFor; self.command = command
        self.networks = networks; self.mounts = mounts; self.size = size
    }

    /// Exit code from "Exited (137) 5 hours ago".
    public var exitCode: Int? {
        guard state == "exited", let open = statusText.firstIndex(of: "("), let close = statusText.firstIndex(of: ")"),
              open < close else { return nil }
        return Int(statusText[statusText.index(after: open)..<close])
    }

    public var status: Status {
        switch state {
        case "running":
            switch health {
            case "unhealthy": return .down
            case "starting": return .degraded
            default: return .ok
            }
        case "restarting": return .degraded
        case "dead": return .down
        case "exited":
            // 0 is a clean exit; 130/137/143 are what `docker stop` and Ctrl-C leave behind.
            if let code = exitCode, ![0, 130, 137, 143].contains(code) { return .down }
            return .idle
        default: return .idle
        }
    }

    /// Host ports you can open in a browser.
    public var publishedPorts: [Int] {
        var seen = Set<Int>()
        return ports.compactMap(\.hostPort).filter { seen.insert($0).inserted }
    }
}

public struct ContainerStats: Sendable, Hashable, Codable {
    public var name: String
    public var cpuPercent: Double
    public var memUsed: Int64
    public var memLimit: Int64
    public var netIn: Int64
    public var netOut: Int64
    public var blockRead: Int64
    public var blockWrite: Int64
    public var pids: Int

    public init(name: String, cpuPercent: Double, memUsed: Int64, memLimit: Int64, netIn: Int64 = 0, netOut: Int64 = 0,
                blockRead: Int64 = 0, blockWrite: Int64 = 0, pids: Int = 0) {
        self.name = name; self.cpuPercent = cpuPercent; self.memUsed = memUsed; self.memLimit = memLimit
        self.netIn = netIn; self.netOut = netOut; self.blockRead = blockRead; self.blockWrite = blockWrite; self.pids = pids
    }
}

public struct Volume: Sendable, Hashable, Identifiable, Codable {
    public var id: String { name }
    public var name: String
    public var driver: String
    public var mountpoint: String
    public var project: String?
    public var anonymous: Bool
    public var size: String?

    public init(name: String, driver: String, mountpoint: String, project: String? = nil, anonymous: Bool = false, size: String? = nil) {
        self.name = name; self.driver = driver; self.mountpoint = mountpoint; self.project = project
        self.anonymous = anonymous; self.size = size
    }
}

public struct DockerImage: Sendable, Hashable, Identifiable, Codable {
    public var id: String
    public var repository: String
    public var tag: String
    public var size: Int64
    public var created: String
    public var containers: Int?

    public init(id: String, repository: String, tag: String, size: Int64, created: String, containers: Int? = nil) {
        self.id = id; self.repository = repository; self.tag = tag; self.size = size; self.created = created; self.containers = containers
    }

    public var reference: String { tag == "<none>" ? repository : "\(repository):\(tag)" }
}

public struct DockerNetwork: Sendable, Hashable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var driver: String
    public var scope: String
    public var `internal`: Bool
    public var created: String

    public init(id: String, name: String, driver: String, scope: String, internal: Bool = false, created: String = "") {
        self.id = id; self.name = name; self.driver = driver; self.scope = scope; self.internal = `internal`; self.created = created
    }

    /// bridge, host and none come with Docker itself.
    public var isBuiltIn: Bool { ["bridge", "host", "none"].contains(name) }
}

public struct Build: Sendable, Hashable, Identifiable, Codable {
    public var id: String { ref }
    public var name: String
    public var ref: String
    public var status: String
    public var created: Date?
    public var completed: Date?
    public var totalSteps: Int
    public var cachedSteps: Int

    public init(name: String, ref: String, status: String, created: Date?, completed: Date?, totalSteps: Int, cachedSteps: Int) {
        self.name = name; self.ref = ref; self.status = status; self.created = created; self.completed = completed
        self.totalSteps = totalSteps; self.cachedSteps = cachedSteps
    }

    public var duration: TimeInterval? {
        guard let created, let completed else { return nil }
        return completed.timeIntervalSince(created)
    }

    public var itemStatus: Status {
        switch status.lowercased() {
        case "completed": return .ok
        case "running": return .degraded
        case "error", "failed": return .down
        default: return .idle
        }
    }
}

// MARK: - Virtual machines (Lima)

public struct VM: Sendable, Hashable, Identifiable, Codable {
    public var id: String { name }
    public var name: String
    /// Running, Stopped, Broken
    public var state: String
    public var vmType: String
    public var arch: String
    public var cpus: Int
    public var memory: Int64
    public var disk: Int64
    public var dir: String
    public var image: String?
    public var sshPort: Int?
    public var mounts: [String]
    public var portForwards: [String]
    public var plain: Bool
    public var hostLoopback: Bool?
    /// Set when another tool owns the VM (Colima keeps its own Lima home); such VMs are shown, never acted on.
    public var managedBy: String?

    public init(name: String, state: String, vmType: String, arch: String, cpus: Int, memory: Int64, disk: Int64, dir: String,
                image: String? = nil, sshPort: Int? = nil, mounts: [String] = [], portForwards: [String] = [], plain: Bool = false,
                hostLoopback: Bool? = nil, managedBy: String? = nil) {
        self.name = name; self.state = state; self.vmType = vmType; self.arch = arch; self.cpus = cpus; self.memory = memory
        self.disk = disk; self.dir = dir; self.image = image; self.sshPort = sshPort; self.mounts = mounts
        self.portForwards = portForwards; self.plain = plain; self.hostLoopback = hostLoopback; self.managedBy = managedBy
    }

    public var isRunning: Bool { state.lowercased() == "running" }

    public var status: Status {
        switch state.lowercased() {
        case "running": return .ok
        case "stopped": return .idle
        case "broken": return .down
        default: return .degraded
        }
    }

    /// "Ubuntu 24.04" from a cloud image URL, best effort.
    public var osName: String? {
        guard let image else { return nil }
        return LimaImage.friendlyName(image)
    }

    /// Lima can only snapshot qemu VMs.
    public var supportsSnapshots: Bool { vmType == "qemu" }
}

public struct VMDisk: Sendable, Hashable, Identifiable, Codable {
    public var id: String { name }
    public var name: String
    public var size: Int64
    public var format: String
    public var instance: String?
    public var dir: String

    public init(name: String, size: Int64, format: String, instance: String?, dir: String) {
        self.name = name; self.size = size; self.format = format; self.instance = instance; self.dir = dir
    }
}

public struct LimaImage: Sendable, Hashable, Identifiable, Codable {
    public var id: String { url }
    public var url: String
    public var size: Int64
    public var lastModified: String

    public init(url: String, size: Int64, lastModified: String) {
        self.url = url; self.size = size; self.lastModified = lastModified
    }

    public var name: String { LimaImage.friendlyName(url) ?? (url as NSString).lastPathComponent }
    public var fileName: String { (url as NSString).lastPathComponent }

    static func friendlyName(_ url: String) -> String? {
        let u = url.lowercased()
        let arch = u.contains("arm64") || u.contains("aarch64") ? "arm64" : (u.contains("amd64") || u.contains("x86_64") ? "x86_64" : nil)
        var name: String?
        if u.contains("ubuntu") {
            let versions = ["26.04", "25.10", "25.04", "24.10", "24.04", "22.04", "20.04"]
            let codenames = ["noble": "24.04", "jammy": "22.04", "focal": "20.04", "plucky": "25.04", "questing": "25.10", "oracular": "24.10"]
            let v = versions.first { u.contains($0) } ?? codenames.first { u.contains("/\($0)/") }?.value
            name = "Ubuntu" + (v.map { " \($0)" } ?? "")
        } else if u.contains("debian") { name = "Debian"
        } else if u.contains("fedora") { name = "Fedora"
        } else if u.contains("alpine") { name = "Alpine"
        } else if u.contains("archlinux") { name = "Arch Linux"
        } else if u.contains("rocky") { name = "Rocky Linux"
        } else if u.contains("almalinux") { name = "AlmaLinux"
        }
        guard let name else { return nil }
        return arch.map { "\(name), \($0)" } ?? name
    }
}

/// A systemd unit inside a VM.
public struct VMService: Sendable, Hashable, Identifiable, Codable {
    public var id: String { "\(vm)/\(unit)" }
    public var vm: String
    public var unit: String
    public var description: String
    public var activeState: String
    public var subState: String
    public var mainPID: Int?
    public var restarts: Int
    public var memory: Int64?
    public var since: String?
    /// Plain words a machine's own report adds, e.g. "22 min ago" for a backup. Shown instead of the unit state.
    public var note: String?

    public init(vm: String, unit: String, description: String = "", activeState: String, subState: String, mainPID: Int? = nil,
                restarts: Int = 0, memory: Int64? = nil, since: String? = nil,
                note: String? = nil) {
        self.vm = vm; self.unit = unit; self.description = description; self.activeState = activeState
        self.subState = subState; self.mainPID = mainPID; self.restarts = restarts; self.memory = memory; self.since = since
        self.note = note
    }

    public var status: Status {
        switch activeState {
        // A timer between runs is "waiting": that is healthy.
        case "active": return ["running", "exited", "waiting"].contains(subState) ? .ok : .degraded
        case "activating", "reloading", "deactivating": return .degraded
        case "failed": return .down
        default: return .idle
        }
    }

    public var stateText: String {
        let state = "\(activeState) (\(subState))"
        guard let note else { return state }
        return status == .down ? "\(state) · \(note)" : note
    }
}

/// Load, memory and disk inside a VM.
public struct VMUsage: Sendable, Hashable, Codable {
    public var load1: Double
    public var memTotal: Int64
    public var memUsed: Int64
    public var diskTotal: Int64
    public var diskUsed: Int64

    public init(load1: Double, memTotal: Int64, memUsed: Int64, diskTotal: Int64, diskUsed: Int64) {
        self.load1 = load1; self.memTotal = memTotal; self.memUsed = memUsed; self.diskTotal = diskTotal; self.diskUsed = diskUsed
    }
}

// MARK: - macOS

/// A launchd job from `launchctl list`.
public struct Job: Sendable, Hashable, Identifiable, Codable {
    public var id: String { label }
    public var label: String
    public var pid: Int?
    public var lastExit: Int
    public var disabled: Bool?

    public init(label: String, pid: Int?, lastExit: Int, disabled: Bool? = nil) {
        self.label = label; self.pid = pid; self.lastExit = lastExit; self.disabled = disabled
    }

    public var status: Status {
        if pid != nil { return .ok }
        if disabled == true { return .idle }
        // Negative values are the signal that ended the last run (e.g. -9, -15): not a failure of the job itself.
        return lastExit > 0 ? .down : .idle
    }
}

public struct ListeningPort: Sendable, Hashable, Identifiable, Codable {
    public var id: String { "\(pid)-\(address):\(port)" }
    public var command: String
    public var pid: Int
    public var user: String
    public var address: String
    public var port: Int
    public var ipv6: Bool

    public init(command: String, pid: Int, user: String, address: String, port: Int, ipv6: Bool) {
        self.command = command; self.pid = pid; self.user = user; self.address = address; self.port = port; self.ipv6 = ipv6
    }

    /// Only reachable from this Mac.
    public var isLocalOnly: Bool { address == "127.0.0.1" || address == "[::1]" || address == "localhost" }
}

public struct CheckResult: Sendable, Hashable, Identifiable, Codable {
    public var id: String { name }
    public var name: String
    public var url: String
    public var code: Int?
    public var latencyMs: Int?
    public var expected: Int
    public var error: String?
    public var at: Date

    public init(name: String, url: String, code: Int?, latencyMs: Int?, expected: Int, error: String? = nil, at: Date = Date()) {
        self.name = name; self.url = url; self.code = code; self.latencyMs = latencyMs; self.expected = expected
        self.error = error; self.at = at
    }

    public var status: Status {
        guard let code, error == nil else { return .down }
        if code != expected { return .down }
        if let latencyMs, latencyMs > 2000 { return .degraded }
        return .ok
    }
}

public struct LogLine: Sendable, Hashable, Identifiable {
    public var id: Int
    public var time: String
    public var message: String
    /// 0 = normal, 1 = info, 2 = warning, 3 = error
    public var level: Int

    public init(id: Int, time: String, message: String, level: Int = 0) {
        self.id = id; self.time = time; self.message = message; self.level = level
    }
}
