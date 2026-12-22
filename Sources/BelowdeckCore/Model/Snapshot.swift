import Foundation

/// Whether one source (Docker, Lima, launchd, ports) could be read on a machine.
public struct SourceState: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// Read fine.
        case ok
        /// Switched off in the config.
        case off
        /// The command isn't installed on that machine.
        case missing
        /// Installed but not answering (Docker daemon stopped, Colima not started).
        case notRunning
        /// Something else went wrong; see `message`.
        case failed
    }

    public var kind: Kind
    public var message: String?

    public init(_ kind: Kind, _ message: String? = nil) {
        self.kind = kind
        self.message = message
    }

    public static let ok = SourceState(.ok)
    public static let off = SourceState(.off)
    public var isOK: Bool { kind == .ok }
}

/// Everything one poll found on one machine.
public struct MachineSnapshot: Sendable {
    public var reachable: Bool
    public var error: String?
    public var updated: Date
    /// How long the poll took, for the footer.
    public var took: TimeInterval

    public var docker: SourceState
    /// "colima", "orbstack", "desktop-linux", "default"...
    public var dockerContext: String?
    public var containers: [Container]
    public var stats: [String: ContainerStats]
    public var volumes: [Volume]
    public var images: [DockerImage]
    public var networks: [DockerNetwork]
    public var builds: [Build]

    public var lima: SourceState
    public var vms: [VM]
    public var disks: [VMDisk]
    public var limaImages: [LimaImage]
    public var services: [VMService]
    public var usage: [String: VMUsage]
    /// Set when the machine is a server that reports about itself: the VM in its report that is the server.
    public var selfVM: String?

    public var launchd: SourceState
    public var jobs: [Job]

    public var ports: SourceState
    public var listening: [ListeningPort]

    public var checks: [CheckResult]

    /// The Mac's own figures; nil when the poll brought none back.
    public var host: HostMetrics?

    public init(reachable: Bool = true, error: String? = nil, updated: Date = Date(), took: TimeInterval = 0,
                docker: SourceState = .off, dockerContext: String? = nil, containers: [Container] = [],
                stats: [String: ContainerStats] = [:], volumes: [Volume] = [], images: [DockerImage] = [],
                networks: [DockerNetwork] = [], builds: [Build] = [], lima: SourceState = .off, vms: [VM] = [],
                disks: [VMDisk] = [], limaImages: [LimaImage] = [], services: [VMService] = [], usage: [String: VMUsage] = [:],
                launchd: SourceState = .off, jobs: [Job] = [], ports: SourceState = .off, listening: [ListeningPort] = [],
                checks: [CheckResult] = [], host: HostMetrics? = nil, selfVM: String? = nil) {
        self.reachable = reachable; self.error = error; self.updated = updated; self.took = took
        self.docker = docker; self.dockerContext = dockerContext; self.containers = containers; self.stats = stats
        self.volumes = volumes; self.images = images; self.networks = networks; self.builds = builds
        self.lima = lima; self.vms = vms; self.disks = disks; self.limaImages = limaImages; self.services = services
        self.usage = usage; self.launchd = launchd; self.jobs = jobs; self.ports = ports; self.listening = listening
        self.checks = checks
        self.host = host
        self.selfVM = selfVM
    }

    public static func unreachable(_ message: String) -> MachineSnapshot {
        MachineSnapshot(reachable: false, error: message, docker: .init(.failed), lima: .init(.failed),
                        launchd: .init(.failed), ports: .init(.failed))
    }

    /// Everything that counts as a problem, for the badge and the "1 problem" pill.
    public var problems: [String] {
        guard reachable else { return [] }
        var out: [String] = []
        out += containers.filter { $0.status.isProblem }.map(\.name)
        out += vms.filter { $0.status == .down }.map(\.name)
        out += services.filter { $0.status == .down }.map { "\($0.vm)/\($0.unit)" }
        out += jobs.filter { $0.status == .down }.map(\.label)
        out += checks.filter { $0.status.isProblem }.map(\.name)
        return out
    }

    /// The number of things shown, for "3 machines · 21 items".
    public var itemCount: Int { containers.count + vms.count + jobs.count + checks.count }

    /// Containers that belong to a Compose project, grouped, plus the loose ones.
    public var composeProjects: [(name: String, containers: [Container])] {
        let grouped = Dictionary(grouping: containers.filter { $0.project != nil }, by: { $0.project! })
        return grouped.keys.sorted().map { ($0, grouped[$0]!.sorted { $0.name < $1.name }) }
    }
}
