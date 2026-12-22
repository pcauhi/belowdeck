import AppKit
import BelowdeckCore
import Combine
import SwiftUI

/// One change worth noticing: something went down, came back, or a machine dropped off.
struct ActivityEvent: Identifiable, Hashable {
    let id = UUID()
    var at: Date
    var machine: String
    var name: String
    var what: String
    var status: Status
}

struct HostHistory {
    var cpu: [Double] = []
    var gpu: [Double] = []
    var mem: [Double] = []
}

/// What the menu bar icon shows.
enum IconState: Equatable {
    case good
    case down(Int)
    case needsYou
}

/// App state: config, the latest snapshot per machine, small histories for the graphs, and the poll loops.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    let isDemo = CommandLine.arguments.contains("--demo")

    @Published private(set) var config: Config
    @Published private(set) var configError: String?
    @Published private(set) var snapshots: [String: MachineSnapshot] = [:]
    @Published private(set) var polling: Set<String> = []
    @Published private(set) var events: [ActivityEvent] = []
    @Published private(set) var actionLog: [ActionLog.Entry] = []
    /// CPU % per container, for the sparklines. Key: "machine/container".
    @Published private(set) var cpuHistory: [String: [Double]] = [:]
    /// Latency per check, for the sparklines and the check graph.
    @Published private(set) var latencyHistory: [String: [Double]] = [:]
    /// Memory and load per VM. Key: "machine/vm".
    @Published private(set) var usageHistory: [String: [VMUsage]] = [:]
    /// CPU, GPU and memory per machine, for the graphs on its card.
    @Published private(set) var hostHistory: [String: HostHistory] = [:]
    @Published private(set) var hostWarnings: [String: HostWarning] = [:]
    @Published var toast: String?

    /// Whether the panel or the dashboard is on screen; polls run faster then.
    var panelOpen = false { didSet { if panelOpen != oldValue, panelOpen { refreshAll() } } }
    var dashboardOpen = false { didSet { if dashboardOpen != oldValue, dashboardOpen { refreshAll() } } }

    private var loops: [String: Task<Void, Never>] = [:]
    private var checkLoops: [Task<Void, Never>] = []
    private var checkResults: [String: CheckResult] = [:]
    private var configWatch: Task<Void, Never>?
    private var configStamp: Date?
    private var pollCount: [String: Int] = [:]

    private init() {
        if CommandLine.arguments.contains("--demo") {
            config = Demo.config
        } else {
            if Args.value("--config") == nil { Config.writeStarterIfMissing() }
            do { config = try Config.load(from: Self.configURL) } catch {
                config = Config()
                configError = "config.json: \(Self.describe(error))"
            }
            configStamp = Self.configModified()
        }
    }

    // MARK: Lifecycle

    func start() {
        if isDemo {
            seedDemo()
            return
        }
        actionLog = ActionLog.read()
        startLoops()
        configWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.reloadConfigIfChanged()
            }
        }
    }

    var interval: Double { panelOpen || dashboardOpen ? config.poll.open : config.poll.closed }

    private func startLoops() {
        loops.values.forEach { $0.cancel() }
        loops = [:]
        checkLoops.forEach { $0.cancel() }
        checkLoops = []
        for m in config.machines where m.enabled {
            loops[m.id] = Task { [weak self] in await self?.loop(m) }
        }
        for check in config.checks {
            checkLoops.append(Task { [weak self] in
                while !Task.isCancelled {
                    let r = await HTTPCheck.run(check)
                    self?.record(r, for: check)
                    try? await Task.sleep(nanoseconds: UInt64(check.every * 1_000_000_000))
                }
            })
        }
    }

    /// Polls again now, on every machine.
    func refreshAll() {
        guard !isDemo else { return }
        for m in config.machines where m.enabled {
            loops[m.id]?.cancel()
            loops[m.id] = Task { [weak self] in await self?.loop(m) }
        }
    }

    private func loop(_ m: Config.Machine) async {
        while !Task.isCancelled {
            await poll(m)
            if Task.isCancelled { return }
            // Back off on a machine that doesn't answer (asleep laptop).
            let reachable = snapshots[m.id]?.reachable ?? true
            let wait = reachable ? interval : max(interval * 3, 60)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private func poll(_ m: Config.Machine) async {
        let n = pollCount[m.id, default: 0]
        pollCount[m.id] = n + 1
        let visible = panelOpen || dashboardOpen
        // Volumes, images and the like change rarely: every 6th poll, or every other one while the dashboard is open.
        let extras = n % (dashboardOpen ? 2 : 6) == 0
        // A `limactl shell` per VM costs a second; do it every other poll while visible, else every 4th.
        let inside = n % (visible ? 2 : 4) == 0
        let opts = Script.Options(sources: Set(m.sources), extras: extras, insideVMs: inside, units: config.lima.units)
        polling.insert(m.id)
        let started = Date()
        let result = await runner(for: m).run(Script.poll(opts), timeout: 45)
        polling.remove(m.id)
        guard !Task.isCancelled else { return }

        var snap: MachineSnapshot
        if case .ssh = m.connection, result.status == 255 || (result.stdout.isEmpty && result.status != 0) {
            snap = .unreachable(Self.sshMessage(result.stderr))
        } else if result.timedOut, result.stdout.isEmpty {
            snap = .unreachable("Timed out")
        } else {
            snap = Collector.snapshot(from: Script.sections(result.stdout), options: opts, config: config,
                                      previous: snapshots[m.id], took: Date().timeIntervalSince(started),
                                      complete: !result.timedOut && result.status == 0)
        }
        snap.checks = config.checks.filter { ($0.machine ?? config.machines.first?.id) == m.id }.compactMap { checkResults[$0.name] }
        apply(snap, to: m)
    }

    private func apply(_ snap: MachineSnapshot, to m: Config.Machine) {
        if let old = snapshots[m.id] { diff(old, snap, machine: m.name) }
        snapshots[m.id] = snap
        // A machine that answered without the Mac's figures (a cut-off poll) keeps its warning.
        hostWarnings[m.id, default: HostWarning()].update(snap.reachable ? snap.host ?? HostMetrics() : nil)
        if let host = snap.host {
            var h = hostHistory[m.id] ?? HostHistory()
            if let v = host.cpu { push(&h.cpu, v) }
            if let v = host.gpu { push(&h.gpu, v) }
            if let v = host.memUsedPercent { push(&h.mem, Double(v)) }
            hostHistory[m.id] = h
        }
        for (name, s) in snap.stats {
            push(&cpuHistory["\(m.id)/\(name)", default: []], s.cpuPercent)
        }
        for (vm, u) in snap.usage {
            var h = usageHistory["\(m.id)/\(vm)", default: []]
            h.append(u)
            if h.count > 60 { h.removeFirst(h.count - 60) }
            usageHistory["\(m.id)/\(vm)"] = h
        }
    }

    private func record(_ r: CheckResult, for check: Config.Check) {
        let old = checkResults[check.name]
        checkResults[check.name] = r
        push(&latencyHistory[check.name, default: []], Double(r.latencyMs ?? 0))
        let owner = check.machine ?? config.machines.first?.id ?? ""
        if var snap = snapshots[owner] {
            if let i = snap.checks.firstIndex(where: { $0.name == r.name }) { snap.checks[i] = r } else { snap.checks.append(r) }
            snapshots[owner] = snap
        }
        if let old, old.status != r.status {
            note(machine: machineName(owner), name: r.name, status: r.status,
                 what: r.status == .ok ? "answers again (\(r.code ?? 0))" : (r.error ?? "returned \(r.code ?? 0)"))
        }
    }

    private func push(_ a: inout [Double], _ v: Double) {
        a.append(v)
        if a.count > 40 { a.removeFirst(a.count - 40) }
    }

    // MARK: Activity

    private func diff(_ old: MachineSnapshot, _ new: MachineSnapshot, machine: String) {
        if old.reachable != new.reachable {
            note(machine: machine, name: machine, status: new.reachable ? .ok : .idle,
                 what: new.reachable ? "is back" : "stopped answering")
        }
        guard old.reachable, new.reachable else { return }
        func compare<T>(_ a: [T], _ b: [T], key: (T) -> String, status: (T) -> Status, text: (T) -> String) {
            let before = Dictionary(a.map { (key($0), $0) }, uniquingKeysWith: { x, _ in x })
            for item in b {
                let k = key(item)
                if let was = before[k] {
                    if status(was) != status(item) { note(machine: machine, name: k, status: status(item), what: text(item)) }
                } else if !a.isEmpty {
                    note(machine: machine, name: k, status: status(item), what: "appeared · \(text(item))")
                }
            }
            let now = Set(b.map(key))
            for (k, _) in before where !now.contains(k) && !b.isEmpty {
                note(machine: machine, name: k, status: .idle, what: "removed")
            }
        }
        compare(old.containers, new.containers, key: \.name, status: \.status, text: { $0.statusText })
        compare(old.vms, new.vms, key: \.name, status: \.status, text: { $0.state })
        compare(old.services, new.services, key: \.id, status: \.status, text: { $0.stateText })
        compare(old.jobs, new.jobs, key: \.label, status: \.status,
                text: { $0.pid.map { "running · PID \($0)" } ?? "last exit \($0.lastExit)" })
    }

    private func note(machine: String, name: String, status: Status, what: String) {
        events.insert(ActivityEvent(at: Date(), machine: machine, name: name, what: what, status: status), at: 0)
        if events.count > 300 { events.removeLast(events.count - 300) }
    }

    // MARK: Queries

    var enabledMachines: [Config.Machine] { config.machines.filter(\.enabled) }

    func machine(_ id: String) -> Config.Machine? { config.machines.first { $0.id == id } }
    func machineName(_ id: String) -> String { machine(id)?.name ?? id }

    func status(of m: Config.Machine) -> Status {
        guard m.enabled else { return .idle }
        guard let s = snapshots[m.id] else { return .unknown }
        if !s.reachable { return m.role == .production ? .degraded : .idle }
        if !s.problems.isEmpty { return .down }
        if hostWarnings[m.id]?.active == true { return .degraded }
        return .ok
    }

    var problemCount: Int {
        enabledMachines.reduce(0) { $0 + (snapshots[$1.id]?.problems.count ?? 0) }
    }

    var iconState: IconState {
        if problemCount > 0 { return .down(problemCount) }
        // An unreachable production machine needs you; an asleep laptop doesn't.
        if configError != nil { return .needsYou }
        if enabledMachines.contains(where: { hostWarnings[$0.id]?.active == true }) { return .needsYou }
        if enabledMachines.contains(where: { m in m.role == .production && snapshots[m.id]?.reachable == false }) { return .needsYou }
        return .good
    }

    var itemCount: Int { enabledMachines.reduce(0) { $0 + (snapshots[$1.id]?.itemCount ?? 0) } }

    var lastUpdated: Date? { snapshots.values.filter(\.reachable).map(\.updated).max() }

    /// `status(of:)` in words. A warned Mac says why, not the generic label for its orange dot.
    func statusLabel(_ m: Config.Machine) -> String {
        let s = status(of: m)
        if s == .degraded, let why = hostWarnings[m.id]?.text { return why }
        return s.label
    }

    /// The first warned machine, for the panel's header.
    var hostWarningLine: String? {
        enabledMachines.lazy.compactMap { m in self.hostWarnings[m.id]?.text.map { "\(m.name): \($0.lowercased())" } }.first
    }

    /// What sits under a machine's name: "This Mac · development", "Asleep · last seen 20:52".
    func subtitle(_ m: Config.Machine) -> String {
        guard m.enabled else { return "Off" }
        if let s = snapshots[m.id], !s.reachable {
            return s.error ?? "Not answering"
        }
        var parts: [String] = []
        if let note = m.note { parts.append(note) } else {
            parts.append(m.connection.isLocal ? "This Mac" : m.role.rawValue.capitalized)
        }
        return parts.joined(separator: " · ")
    }

    /// "1 VM · 7 containers · 3 jobs" for the collapsed machine cards.
    func summary(_ m: Config.Machine) -> String {
        guard m.enabled else { return [m.note, "Off"].compactMap { $0 }.joined(separator: " · ") }
        guard let s = snapshots[m.id] else { return polling.contains(m.id) ? "Connecting…" : "Waiting" }
        guard s.reachable else { return s.error ?? "Not answering" }
        var parts = [m.note ?? (m.connection.isLocal ? "This Mac" : m.role.rawValue.capitalized)]
        if let why = hostWarnings[m.id]?.text { parts.insert(why, at: 0) }
        if !s.vms.isEmpty { parts.append(plural(s.vms.count, "VM")) }
        if s.docker.isOK { parts.append(plural(s.containers.filter { $0.state == "running" }.count, "app")) }
        if !s.problems.isEmpty { parts.append(plural(s.problems.count, "problem")) }
        return parts.joined(separator: " · ")
    }

    /// "Docker · Colima", "Docker · OrbStack".
    func dockerTool(_ s: MachineSnapshot?) -> String {
        guard let ctx = s?.dockerContext, !ctx.isEmpty else { return "Docker" }
        switch ctx {
        case "colima": return "Docker · Colima"
        case "orbstack": return "Docker · OrbStack"
        case "desktop-linux": return "Docker Desktop"
        case "default": return "Docker"
        default: return "Docker · \(ctx)"
        }
    }

    func runner(for m: Config.Machine) -> Runner {
        switch m.connection {
        case .local: return LocalRunner()
        case .ssh(let host): return SSHRunner(host: host)
        }
    }

    // MARK: Reads and actions

    /// Runs one read-only command for a detail view.
    func read(_ command: String, on machineID: String, timeout: TimeInterval = 20) async -> RunResult {
        guard let m = machine(machineID) else { return RunResult(stdout: "", status: 1) }
        if isDemo { return RunResult(stdout: "") }
        return await runner(for: m).run(Script.path + "\n" + command + "\n", timeout: timeout)
    }

    func request(_ verb: Verb, _ target: Target, on machineID: String) -> Result<ActionRequest, ActionPolicy.Denied> {
        guard let m = machine(machineID), let s = snapshots[machineID] else { return .failure(.notSeen) }
        return ActionPolicy.request(verb, target, machine: m, snapshot: s)
    }

    func canAct(on machineID: String) -> Bool {
        guard let m = machine(machineID) else { return false }
        return m.actionsAllowed && snapshots[machineID]?.reachable == true
    }

    /// Runs a confirmed action, logs it, and polls again.
    func perform(_ r: ActionRequest) async {
        guard let m = machine(r.machineID) else { return }
        // Check once more against the freshest snapshot: the item may have gone since the sheet opened.
        guard case .success = request(r.verb, r.target, on: r.machineID) else {
            toast = "Not run: \(r.target.name) is no longer there"
            return
        }
        if isDemo {
            toast = "\(r.verb.title) \(r.target.name): done (demo)"
            return
        }
        let result = await runner(for: m).run(Script.path + "\n" + r.command + "\n", timeout: 120)
        let entry = ActionLog.Entry(at: Date(), machine: m.name, command: r.command, status: result.status,
                                    output: String((result.stdout + result.stderr).suffix(2000)))
        ActionLog.append(entry)
        actionLog.insert(entry, at: 0)
        toast = result.status == 0 ? "\(r.verb.title) \(r.target.name): done" : "\(r.verb.title) \(r.target.name) failed (exit \(result.status))"
        note(machine: m.name, name: r.target.name, status: result.status == 0 ? .ok : .down,
             what: "\(r.verb.rawValue) \(result.status == 0 ? "ran" : "failed, exit \(result.status)")")
        loops[m.id]?.cancel()
        loops[m.id] = Task { [weak self] in await self?.loop(m) }
    }

    // MARK: Config

    /// Opens Settings, optionally on one machine.
    func openSettings(_ pane: SettingsPane? = nil, machine: String? = nil) {
        if let pane { SettingsModel.shared.pane = pane }
        if let machine { SettingsModel.shared.selectedMachine = machine }
        SceneActions.shared.openSettings()
    }

    func openConfig() {
        if isDemo { return }
        if Args.value("--config") == nil { Config.writeStarterIfMissing() }
        NSWorkspace.shared.open(Self.configURL)
    }

    /// `--config <path>` reads another file, for development and screenshots.
    static var configURL: URL { Args.value("--config").map { URL(fileURLWithPath: $0) } ?? Config.fileURL }

    private static func configModified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: configURL.path))?[.modificationDate] as? Date
    }

    /// Reads config.json again right away, after Settings saved it.
    func reloadConfigNow() {
        configStamp = nil
        reloadConfigIfChanged()
    }

    private func reloadConfigIfChanged() {
        guard !isDemo else { return }
        let stamp = Self.configModified()
        guard stamp != configStamp || configStamp == nil else { return }
        configStamp = stamp
        do {
            let next = try Config.load(from: Self.configURL)
            configError = nil
            if next != config {
                config = next
                snapshots = snapshots.filter { id, _ in next.machines.contains { $0.id == id && $0.enabled } }
                startLoops()
            }
        } catch {
            configError = "config.json: \(Self.describe(error))"
        }
    }

    static func describe(_ error: Error) -> String {
        if case DecodingError.dataCorrupted(let c) = error { return c.debugDescription }
        if case DecodingError.keyNotFound(let k, _) = error { return "missing \"\(k.stringValue)\"" }
        if case DecodingError.typeMismatch(_, let c) = error {
            return "wrong type at \(c.codingPath.map(\.stringValue).joined(separator: "."))"
        }
        return error.localizedDescription
    }

    static func sshMessage(_ stderr: String) -> String {
        let e = stderr.lowercased()
        if e.contains("permission denied") { return "SSH key not accepted" }
        if e.contains("could not resolve") { return "Unknown host" }
        if e.contains("timed out") || e.contains("no route") || e.contains("host is down") { return "Asleep or offline" }
        if e.contains("connection refused") { return "SSH is off (Remote Login)" }
        if e.contains("host key verification failed") { return "Host key changed" }
        return stderr.split(whereSeparator: \.isNewline).last.map(String.init) ?? "Not answering"
    }

    // MARK: Demo

    /// A believable history for the demo: a quiet baseline with noise and the odd short burst, like real CPU, not
    /// a smooth wave. The same seed always gives the same series, so screenshots are repeatable.
    nonisolated static func demoSeries(_ seed: Double, _ base: Double, _ amp: Double, floor: Double, count: Int = 40) -> [Double] {
        var state = UInt64(abs(seed * 1_000_003).rounded()) &+ 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        var level = base, out: [Double] = []
        var burst = 0
        for _ in 0..<count {
            if burst == 0, next() < 0.08 { burst = 2 + Int(next() * 3) }
            let target = burst > 0 ? base + amp * (1.2 + next()) : base + amp * (next() - 0.5) * 0.6
            if burst > 0 { burst -= 1 }
            level += (target - level) * 0.6
            out.append(max(floor, level))
        }
        return out
    }

    private func seedDemo() {
        for m in config.machines {
            snapshots[m.id] = Demo.snapshot(for: m.id)
        }
        func series(_ seed: Double, _ base: Double, _ amp: Double) -> [Double] { Store.demoSeries(seed, base, amp, floor: 0.2) }
        for (i, c) in (snapshots["studio"]?.containers ?? []).enumerated() where c.state == "running" {
            let s = snapshots["studio"]?.stats[c.name]?.cpuPercent ?? 1
            cpuHistory["studio/\(c.name)"] = series(Double(i), s, max(0.4, s * 0.5))
        }
        for (i, m) in config.machines.enumerated() {
            guard let h = snapshots[m.id]?.host else { continue }
            hostHistory[m.id] = HostHistory(cpu: series(Double(i) + 11, h.cpu ?? 1, 8), gpu: series(Double(i) + 13, h.gpu ?? 0, 4),
                                            mem: series(Double(i) + 17, Double(h.memUsedPercent ?? 0), 3))
        }
        latencyHistory["Staging ping"] = series(3, 84, 20)
        latencyHistory["API health"] = series(5, 9, 3)
        let gib: Int64 = 1 << 30
        usageHistory["studio/devbox"] = (0..<40).map { i in
            VMUsage(load1: Store.demoSeries(7, 0.4, 0.5, floor: 0.05)[i], memTotal: 8 * gib,
                    memUsed: Int64(3.2 * Double(gib) + 0.2 * Double(gib) * sin(Double(i) * 0.3)), diskTotal: 60 * gib, diskUsed: 22 * gib)
        }
        usageHistory["web/web"] = (0..<40).map { i in
            VMUsage(load1: Store.demoSeries(21, 0.3, 0.5, floor: 0.05)[i], memTotal: 4 * gib,
                    memUsed: Int64(Store.demoSeries(23, 1.8, 0.25, floor: 1)[i] * Double(gib)),
                    diskTotal: 40 * gib, diskUsed: 10 * gib + Int64(i) * gib / 40)
        }
        let now = Date()
        events = [
            ActivityEvent(at: now.addingTimeInterval(-120), machine: "Studio", name: "shop-api", what: "Up 4 minutes (unhealthy)", status: .down),
            ActivityEvent(at: now.addingTimeInterval(-300), machine: "Studio", name: "shop-api", what: "restart ran", status: .ok),
            ActivityEvent(at: now.addingTimeInterval(-1900), machine: "Laptop", name: "Laptop", what: "stopped answering", status: .idle),
            ActivityEvent(at: now.addingTimeInterval(-3600), machine: "Studio", name: "fixture", what: "Exited (0) 5 hours ago", status: .idle),
            ActivityEvent(at: now.addingTimeInterval(-7200), machine: "Prod mini", name: "app-server.service", what: "active (running)", status: .ok),
        ]
        actionLog = [
            ActionLog.Entry(at: now.addingTimeInterval(-300), machine: "Studio", command: "docker restart shop-api", status: 0, output: "shop-api"),
            ActionLog.Entry(at: now.addingTimeInterval(-86400), machine: "Studio",
                            command: "limactl shell --workdir / devbox -- sudo -n systemctl restart app-server.service", status: 0, output: ""),
        ]
    }
}

func plural(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }
