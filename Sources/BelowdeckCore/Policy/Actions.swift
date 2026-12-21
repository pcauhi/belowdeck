import Foundation

/// Something an action or a log read can point at. Names only ever come from what a collector saw.
public enum Target: Hashable, Sendable {
    case container(String)
    case vm(String)
    case service(vm: String, unit: String)
    case job(String)

    public var name: String {
        switch self {
        case .container(let n), .vm(let n), .job(let n): return n
        case .service(_, let unit): return unit
        }
    }
}

public enum Verb: String, Sendable, CaseIterable {
    case start, stop, restart

    public var title: String { rawValue.capitalized }
}

/// A confirmed-before-running action: the confirm sheet shows `command` exactly as it will run.
public struct ActionRequest: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public var machineID: String
    public var machineName: String
    public var verb: Verb
    public var target: Target
    public var command: String
    public var title: String
    public var detail: String

    public static func == (a: ActionRequest, b: ActionRequest) -> Bool { a.id == b.id }
}

public enum ActionPolicy {
    public enum Denied: Error, Equatable, Sendable {
        case actionsOff
        case production
        case notSeen
        case unsupported

        public var reason: String {
            switch self {
            case .actionsOff: return "Actions are off for this machine"
            case .production: return "Production machines are view only"
            case .notSeen: return "Not in the latest list"
            case .unsupported: return "Managed by another tool (use its own start and stop)"
            }
        }
    }

    /// Builds the request, or says why it isn't allowed. Nothing runs here.
    public static func request(_ verb: Verb, _ target: Target, machine: Config.Machine,
                               snapshot: MachineSnapshot) -> Result<ActionRequest, Denied> {
        if machine.role == .production { return .failure(.production) }
        if !machine.allowActions { return .failure(.actionsOff) }
        guard seen(target, in: snapshot) else { return .failure(.notSeen) }
        if case .vm(let n) = target, snapshot.vms.first(where: { $0.name == n })?.managedBy != nil { return .failure(.unsupported) }
        guard let command = command(verb, target) else { return .failure(.unsupported) }
        let what: String
        let detail: String
        switch target {
        case .container(let n):
            what = n
            detail = verb == .start ? "Starts the container." : "The app inside is offline while it \(verb == .stop ? "stays stopped" : "restarts")."
        case .vm(let n):
            what = n
            detail = verb == .start ? "Boots the virtual machine." : "Everything inside the VM stops\(verb == .restart ? " for a minute while it boots again" : "")."
        case .service(let vm, let unit):
            what = "\(unit) on \(vm)"
            detail = "The service is offline \(verb == .restart ? "for a few seconds while it restarts" : verb == .stop ? "until you start it again" : "until it finishes starting")."
        case .job(let label):
            what = label
            detail = verb == .stop ? "Sends the job SIGTERM. launchd may start it again if it keeps alive." : "Runs the job now\(verb == .restart ? ", killing the current run first" : "")."
        }
        return .success(ActionRequest(
            machineID: machine.id, machineName: machine.name, verb: verb, target: target, command: command,
            title: "\(verb.title) \(what)?", detail: "\(detail) This runs on \(machine.name) as you."
        ))
    }

    static func seen(_ target: Target, in s: MachineSnapshot) -> Bool {
        switch target {
        case .container(let n): return s.containers.contains { $0.name == n }
        case .vm(let n): return s.vms.contains { $0.name == n }
        case .service(let vm, let unit): return s.services.contains { $0.vm == vm && $0.unit == unit }
        case .job(let l): return s.jobs.contains { $0.label == l }
        }
    }

    /// The fixed verbs, with every name shell quoted. There is no free-form command.
    public static func command(_ verb: Verb, _ target: Target) -> String? {
        switch target {
        case .container(let n):
            return "docker \(verb.rawValue) \(shellQuote(n))"
        case .vm(let n):
            switch verb {
            case .start: return "limactl start \(shellQuote(n))"
            case .stop: return "limactl stop \(shellQuote(n))"
            case .restart: return "limactl stop \(shellQuote(n)) && limactl start \(shellQuote(n))"
            }
        case .service(let vm, let unit):
            return "limactl shell --workdir / \(shellQuote(vm)) -- sudo -n systemctl \(verb.rawValue) \(shellQuote(unit))"
        case .job(let label):
            let svc = "gui/$(id -u)/\(shellQuote(label))"
            switch verb {
            case .start: return "launchctl kickstart \(svc)"
            case .restart: return "launchctl kickstart -k \(svc)"
            case .stop: return "launchctl kill SIGTERM \(svc)"
            }
        }
    }
}

/// Read-only commands run on demand by the detail views.
public enum Reads {
    public static func logs(_ target: Target, vmDir: String? = nil, lines: Int = 200) -> String {
        switch target {
        case .container(let n):
            return "docker logs --tail \(lines) --timestamps \(shellQuote(n))"
        case .service(let vm, let unit):
            return "limactl shell --workdir / \(shellQuote(vm)) -- sudo -n journalctl -u \(shellQuote(unit)) -n \(lines) -o json --no-pager"
        case .vm(let n):
            // The host agent's log: boots, port forwards, errors.
            let dir = vmDir.map(shellQuote) ?? "\"$HOME/.lima/\(n)\""
            return "tail -n \(lines) \(dir)/ha.stderr.log"
        case .job(let label):
            return "launchctl print gui/$(id -u)/\(shellQuote(label))"
        }
    }

    public static func tail(_ path: String, lines: Int = 200) -> String {
        "tail -n \(lines) \(shellQuote(path))"
    }

    public static func containerStats(_ name: String) -> String {
        "docker stats --no-stream --format '{{json .}}' \(shellQuote(name))"
    }

    public static func processStats(_ pid: Int) -> String {
        "ps -o %cpu=,rss= -p \(pid)"
    }

    /// For the "Copy shell command" button.
    public static func shell(_ target: Target, sshHost: String?) -> String? {
        let inner: String
        switch target {
        case .container(let n): inner = "docker exec -it \(shellQuote(n)) sh"
        case .vm(let n): inner = "limactl shell \(shellQuote(n))"
        case .service(let vm, _): inner = "limactl shell \(shellQuote(vm))"
        case .job: return nil
        }
        guard let sshHost else { return inner }
        return "ssh -t \(shellQuote(sshHost)) \(shellQuote(inner))"
    }
}

/// `~/Library/Application Support/Belowdeck/actions.log`: one JSON line per action that ran.
public enum ActionLog {
    public struct Entry: Codable, Sendable, Identifiable, Hashable {
        public var id: String { "\(at.timeIntervalSince1970)-\(command)" }
        public var at: Date
        public var machine: String
        public var command: String
        public var status: Int32
        public var output: String

        public init(at: Date, machine: String, command: String, status: Int32, output: String) {
            self.at = at; self.machine = machine; self.command = command; self.status = status; self.output = output
        }
    }

    public static var url: URL { Config.directory.appendingPathComponent("actions.log") }

    public static func append(_ e: Entry, to url: URL = url) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard var data = try? enc.encode(e) else { return }
        data.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    public static func read(from url: URL = url, limit: Int = 200) -> [Entry] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return text.split(whereSeparator: \.isNewline).suffix(limit).compactMap { try? dec.decode(Entry.self, from: Data($0.utf8)) }
            .reversed()
    }
}
