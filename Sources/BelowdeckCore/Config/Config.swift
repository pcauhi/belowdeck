import Foundation

/// The one config file: `~/Library/Application Support/Belowdeck/config.json`.
/// Every key is optional; a missing file means "this Mac only, read only".
public struct Config: Codable, Sendable, Equatable {
    public var poll: Poll
    public var machines: [Machine]
    public var launchd: Launchd
    public var lima: Lima
    public var checks: [Check]

    public init(poll: Poll = Poll(), machines: [Machine] = [.thisMac], launchd: Launchd = Launchd(), lima: Lima = Lima(),
                checks: [Check] = []) {
        self.poll = poll; self.machines = machines; self.launchd = launchd; self.lima = lima; self.checks = checks
    }

    public struct Poll: Codable, Sendable, Equatable {
        /// Seconds between polls while the panel or dashboard is open.
        public var open: Double
        /// Seconds between polls while nothing is on screen.
        public var closed: Double

        public init(open: Double = 5, closed: Double = 30) { self.open = open; self.closed = closed }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            open = max(2, try c.decodeIfPresent(Double.self, forKey: .open) ?? 5)
            closed = max(5, try c.decodeIfPresent(Double.self, forKey: .closed) ?? 30)
        }
    }

    public enum Connection: Codable, Sendable, Equatable {
        case local
        /// An alias or host from your `~/.ssh/config`.
        case ssh(String)

        public init(from decoder: Decoder) throws {
            if let s = try? decoder.singleValueContainer().decode(String.self) {
                self = s == "local" ? .local : .ssh(s)
                return
            }
            struct SSH: Codable { var ssh: String }
            self = .ssh(try SSH(from: decoder).ssh)
        }

        public func encode(to encoder: Encoder) throws {
            switch self {
            case .local:
                var c = encoder.singleValueContainer()
                try c.encode("local")
            case .ssh(let host):
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(host, forKey: .ssh)
            }
        }

        private enum CodingKeys: String, CodingKey { case ssh }

        public var isLocal: Bool { self == .local }
    }

    public enum Source: String, Codable, Sendable, CaseIterable {
        case lima, docker, launchd, ports
    }

    public struct Machine: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var connection: Connection
        public var role: Role
        /// Start, stop and restart. Off unless you turn it on, and ignored for production machines.
        public var allowActions: Bool
        public var enabled: Bool
        public var sources: [Source]
        /// Shown under the name, e.g. "M4 · production".
        public var note: String?

        public init(id: String, name: String, connection: Connection, role: Role = .development, allowActions: Bool = false,
                    enabled: Bool = true, sources: [Source] = Source.allCases, note: String? = nil) {
            self.id = id; self.name = name; self.connection = connection; self.role = role
            self.allowActions = allowActions; self.enabled = enabled; self.sources = sources; self.note = note
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
            connection = try c.decodeIfPresent(Connection.self, forKey: .connection) ?? .local
            role = try c.decodeIfPresent(Role.self, forKey: .role) ?? .development
            allowActions = try c.decodeIfPresent(Bool.self, forKey: .allowActions) ?? false
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
            sources = try c.decodeIfPresent([Source].self, forKey: .sources) ?? Source.allCases
            note = try c.decodeIfPresent(String.self, forKey: .note)
        }

        /// Actions are possible only when switched on and the machine isn't production.
        public var actionsAllowed: Bool { allowActions && role != .production }

        public static let thisMac = Machine(id: "local", name: Host.current().localizedName ?? "This Mac", connection: .local)
    }

    public struct Launchd: Codable, Sendable, Equatable {
        /// Label patterns to show, with `*` wildcards. Empty shows every job that isn't Apple's own.
        public var labels: [String]
        /// Labels to hide even when they match.
        public var hide: [String]

        public init(labels: [String] = [], hide: [String] = []) { self.labels = labels; self.hide = hide }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            labels = try c.decodeIfPresent([String].self, forKey: .labels) ?? []
            hide = try c.decodeIfPresent([String].self, forKey: .hide) ?? []
        }

        public func shows(_ label: String) -> Bool {
            if hide.contains(where: { Glob.matches($0, label) }) { return false }
            if labels.isEmpty {
                // Apple's own agents and the per-app `application.*` entries are noise for this app.
                return !label.hasPrefix("com.apple.") && !label.hasPrefix("application.")
            }
            return labels.contains { Glob.matches($0, label) }
        }
    }

    public struct Lima: Codable, Sendable, Equatable {
        /// systemd units to watch inside each VM, by VM name. A VM not listed shows its running and failed
        /// services, minus the stock ones every Linux has.
        public var units: [String: [String]]

        public init(units: [String: [String]] = [:]) { self.units = units }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            units = try c.decodeIfPresent([String: [String]].self, forKey: .units) ?? [:]
        }
    }

    public struct Check: Codable, Sendable, Equatable, Identifiable {
        public var id: String { name }
        public var name: String
        public var url: String
        /// The machine whose list shows this check. Checks always run from this Mac.
        public var machine: String?
        public var expect: Int
        /// Seconds between checks.
        public var every: Double

        public init(name: String, url: String, machine: String? = nil, expect: Int = 200, every: Double = 60) {
            self.name = name; self.url = url; self.machine = machine; self.expect = expect; self.every = every
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            url = try c.decode(String.self, forKey: .url)
            machine = try c.decodeIfPresent(String.self, forKey: .machine)
            expect = try c.decodeIfPresent(Int.self, forKey: .expect) ?? 200
            every = max(10, try c.decodeIfPresent(Double.self, forKey: .every) ?? 60)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        poll = try c.decodeIfPresent(Poll.self, forKey: .poll) ?? Poll()
        machines = try c.decodeIfPresent([Machine].self, forKey: .machines) ?? [.thisMac]
        launchd = try c.decodeIfPresent(Launchd.self, forKey: .launchd) ?? Launchd()
        lima = try c.decodeIfPresent(Lima.self, forKey: .lima) ?? Lima()
        checks = try c.decodeIfPresent([Check].self, forKey: .checks) ?? []
    }

    // MARK: Loading

    public static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Belowdeck")
    }

    public static var fileURL: URL { directory.appendingPathComponent("config.json") }

    public static func decode(_ data: Data) throws -> Config {
        try JSONDecoder().decode(Config.self, from: data)
    }

    /// Reads the config file. A missing file gives the defaults; a broken one throws so the UI can say so.
    public static func load(from url: URL = fileURL) throws -> Config {
        guard FileManager.default.fileExists(atPath: url.path) else { return Config() }
        return try decode(Data(contentsOf: url))
    }

    /// Writes a starter config the first time, so there is something to open and edit.
    public static func writeStarterIfMissing(at url: URL = fileURL) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try? enc.encode(Config()).write(to: url)
    }
}

/// `*` wildcards for label filters.
public enum Glob {
    public static func matches(_ pattern: String, _ text: String) -> Bool {
        let parts = pattern.split(separator: "*", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 1 { return pattern == text }
        var rest = Substring(text)
        for (i, part) in parts.enumerated() {
            if part.isEmpty { continue }
            if i == 0 {
                guard rest.hasPrefix(part) else { return false }
                rest = rest.dropFirst(part.count)
            } else if i == parts.count - 1 {
                return rest.hasSuffix(part)
            } else {
                guard let r = rest.range(of: part) else { return false }
                rest = rest[r.upperBound...]
            }
        }
        return true
    }
}
