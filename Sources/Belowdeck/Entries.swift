import BelowdeckCore
import SwiftUI

/// The dashboard's pages, grouped in the sidebar under plain words.
enum Page: String, CaseIterable, Hashable {
    case containers, volumes, images, builds, networks
    case machines, disks, osImages, snapshots
    case jobs, ports, checks
    case activity, actionLog

    var title: String {
        switch self {
        case .containers: return "Containers"
        case .volumes: return "Volumes"
        case .images: return "Images"
        case .builds: return "Builds"
        case .networks: return "Networks"
        case .machines: return "Machines"
        case .disks: return "Disks"
        case .osImages: return "OS images"
        case .snapshots: return "Snapshots"
        case .jobs: return "Background jobs"
        case .ports: return "Ports"
        case .checks: return "Checks"
        case .activity: return "Activity"
        case .actionLog: return "Action log"
        }
    }

    var symbol: String {
        switch self {
        case .containers: return "shippingbox"
        case .volumes: return "cylinder"
        case .images: return "square.stack.3d.up"
        case .builds: return "hammer"
        case .networks: return "network"
        case .machines: return "display"
        case .disks: return "internaldrive"
        case .osImages: return "opticaldisc"
        case .snapshots: return "camera"
        case .jobs: return "gearshape.2"
        case .ports: return "powerplug"
        case .checks: return "waveform.path.ecg"
        case .activity: return "clock.arrow.circlepath"
        case .actionLog: return "list.bullet.rectangle"
        }
    }

    /// The tool behind the page, for the small print.
    @MainActor func tool(_ store: Store, _ s: MachineSnapshot?) -> String {
        switch self {
        case .containers, .volumes, .images, .builds, .networks: return store.dockerTool(s)
        case .machines, .disks, .osImages, .snapshots: return "Lima"
        case .jobs: return "launchd"
        case .ports: return "lsof"
        case .checks: return "HTTP"
        case .activity, .actionLog: return "Belowdeck"
        }
    }
}

struct SidebarGroup: Identifiable {
    var id: String { title }
    var title: String
    var tool: String
    var pages: [Page]
}

/// Payload of one row, typed by source.
enum Payload: Hashable {
    case container(Container)
    case project(String, [Container])
    case volume(Volume)
    case image(DockerImage)
    case build(Build)
    case network(DockerNetwork)
    case vm(VM)
    case disk(VMDisk)
    case osImage(LimaImage)
    case service(VMService)
    case job(Job)
    case port(ListeningPort)
    case check(CheckResult)
    case event(ActivityEvent)
    case action(ActionLog.Entry)
}

/// One row in a list, in the panel or the dashboard.
struct Entry: Identifiable, Hashable {
    var id: String
    var name: String
    var sub: String
    var status: Status
    var symbol: String
    /// Right-aligned small text: a port, a size.
    var trailing: String = ""
    var children: [Entry] = []
    var payload: Payload

    var target: Target? {
        switch payload {
        case .container(let c): return .container(c.name)
        case .vm(let v): return .vm(v.name)
        case .service(let s): return .service(vm: s.vm, unit: s.unit)
        case .job(let j): return .job(j.label)
        default: return nil
        }
    }

    var searchText: String { (name + " " + sub + " " + children.map(\.name).joined(separator: " ")).lowercased() }
}

@MainActor
enum Entries {
    static func container(_ c: Container) -> Entry {
        var sub = c.image
        let st: String
        switch c.status {
        case .down: st = c.state == "running" ? (c.health ?? "unhealthy") : c.statusText
        default: st = c.statusText.replacingOccurrences(of: " (healthy)", with: "")
        }
        sub += " · " + st
        if c.health == "healthy", c.state == "running" { sub += " · healthy" }
        return Entry(id: "c:\(c.name)", name: c.name, sub: sub, status: c.status, symbol: "shippingbox",
                     trailing: c.publishedPorts.first.map(String.init) ?? "", payload: .container(c))
    }

    static func containers(_ s: MachineSnapshot) -> [Entry] {
        var out: [Entry] = []
        for (name, cs) in s.composeProjects {
            let children = cs.map(container).sorted(by: order)
            let problems = cs.filter { $0.status.isProblem }.count
            let running = cs.filter { $0.state == "running" }.count
            var sub = "Compose · \(plural(cs.count, "container"))"
            if problems > 0 { sub += " · \(problems) \(cs.contains { $0.health == "unhealthy" && $0.state == "running" } ? "unhealthy" : "down")" }
            else if running < cs.count { sub += " · \(running) running" }
            let worst = cs.map(\.status).min { $0.severity < $1.severity } ?? .idle
            out.append(Entry(id: "p:\(name)", name: name, sub: sub, status: worst, symbol: "square.stack.3d.up",
                             children: children, payload: .project(name, cs)))
        }
        out += s.containers.filter { $0.project == nil }.map(container)
        return out.sorted(by: order)
    }

    /// Problems first, then running, then stopped; by name within each.
    static func order(_ a: Entry, _ b: Entry) -> Bool {
        if a.status.severity != b.status.severity { return a.status.severity < b.status.severity }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    static func vm(_ v: VM, usage: VMUsage?, services: [VMService]) -> Entry {
        var sub = "\(v.state) · \(v.cpus) CPU · \(Bytes.format(v.memory)) · \(Bytes.format(v.disk)) · \(v.vmType)"
        if v.isRunning, let main = services.first(where: { !LimaParser.isStock($0.unit) }) {
            sub = "\(v.state) · \(main.unit.replacingOccurrences(of: ".service", with: "")) \(main.activeState)"
            if let usage { sub += " · \(Bytes.format(usage.memUsed)) used" }
        }
        if let owner = v.managedBy {
            sub = "\(v.state) · \(owner)'s Docker VM · \(v.cpus) CPU · \(Bytes.format(v.memory))"
        }
        let worstService = services.map(\.status).min { $0.severity < $1.severity }
        let status = v.status == .ok && worstService == .down ? .down : v.status
        return Entry(id: "vm:\(v.name)", name: v.name, sub: sub, status: status, symbol: "display",
                     trailing: v.sshPort.map { _ in "ssh" } ?? "", payload: .vm(v))
    }

    static func job(_ j: Job) -> Entry {
        var sub: String
        if let pid = j.pid { sub = "Running · PID \(pid)" }
        else if j.disabled == true { sub = "Disabled" }
        else if j.lastExit > 0 { sub = "Last run failed · exit \(j.lastExit)" }
        else if j.lastExit < 0 { sub = "Stopped by signal \(-j.lastExit)" }
        else { sub = "Waiting · last exit 0" }
        return Entry(id: "j:\(j.label)", name: j.label, sub: sub, status: j.status, symbol: "gearshape.2",
                     trailing: j.pid.map { "PID \($0)" } ?? (j.lastExit != 0 ? "exit \(j.lastExit)" : ""), payload: .job(j))
    }

    static func check(_ c: CheckResult) -> Entry {
        let host = URL(string: c.url).map { ($0.host ?? "") + ($0.port.map { ":\($0)" } ?? "") + $0.path } ?? c.url
        let meta = c.error != nil ? "no answer" : "\(c.code.map(String.init) ?? "–") · \(c.latencyMs.map { "\($0) ms" } ?? "–")"
        return Entry(id: "k:\(c.name)", name: c.name, sub: "GET \(host)", status: c.status, symbol: "waveform.path.ecg",
                     trailing: meta, payload: .check(c))
    }

    static func port(_ p: ListeningPort) -> Entry {
        let where_ = p.address == "*" ? "all interfaces" : (p.isLocalOnly ? "this Mac only" : p.address)
        return Entry(id: "port:\(p.id)", name: "\(p.port)", sub: "\(p.command) · PID \(p.pid) · \(where_)",
                     status: .ok, symbol: "powerplug", trailing: p.command, payload: .port(p))
    }

    /// The rows of a dashboard page.
    static func page(_ page: Page, _ s: MachineSnapshot, store: Store, machineID: String) -> [Entry] {
        switch page {
        case .containers:
            return containers(s)
        case .volumes:
            return s.volumes.sorted { ($0.anonymous ? 1 : 0, $0.name) < ($1.anonymous ? 1 : 0, $1.name) }.map { v in
                let used = s.containers.filter { $0.mounts.contains { m in v.name.hasPrefix(m.replacingOccurrences(of: "…", with: "")) } }
                var sub = v.anonymous ? "Anonymous" : (v.project.map { "Compose · \($0)" } ?? v.driver)
                if let size = v.size { sub += " · \(size)" }
                if !used.isEmpty { sub += " · used by \(used.map(\.name).joined(separator: ", "))" }
                return Entry(id: "v:\(v.name)", name: v.anonymous ? String(v.name.prefix(12)) : v.name, sub: sub,
                             status: used.isEmpty ? .idle : .ok, symbol: "cylinder", payload: .volume(v))
            }
        case .images:
            return s.images.sorted { $0.size > $1.size }.map { i in
                let inUse = (i.containers ?? 0) > 0 || s.containers.contains { $0.image == i.reference }
                return Entry(id: "i:\(i.id)", name: i.reference, sub: "\(Bytes.format(i.size)) · \(i.created)\(inUse ? " · in use" : "")",
                             status: inUse ? .ok : .idle, symbol: "square.stack.3d.up", trailing: String(i.id.prefix(7)), payload: .image(i))
            }
        case .builds:
            return s.builds.sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }.map { b in
                var sub = b.status
                if let d = b.duration { sub += " · \(Format.duration(d))" }
                sub += " · \(b.cachedSteps) of \(b.totalSteps) steps cached"
                if let c = b.created { sub += " · \(Format.ago(c))" }
                return Entry(id: "b:\(b.ref)", name: b.name.isEmpty ? String(b.ref.suffix(10)) : b.name, sub: sub,
                             status: b.itemStatus, symbol: "hammer", payload: .build(b))
            }
        case .networks:
            return s.networks.map { n in
                let members = s.containers.filter { $0.networks.contains(n.name) && $0.state == "running" }.count
                return Entry(id: "n:\(n.id)", name: n.name, sub: "\(n.driver) · \(n.scope)\(n.isBuiltIn ? " · built in" : "") · \(plural(members, "running container"))",
                             status: members > 0 ? .ok : .idle, symbol: "network", payload: .network(n))
            }
        case .machines:
            return s.vms.map { v in vm(v, usage: s.usage[v.name], services: s.services.filter { $0.vm == v.name }) }
        case .disks:
            return s.disks.map { d in
                Entry(id: "d:\(d.name)", name: d.name, sub: "\(Bytes.format(d.size)) · \(d.format)\(d.instance.map { " · in use by \($0)" } ?? " · not attached")",
                      status: d.instance == nil ? .idle : .ok, symbol: "internaldrive", payload: .disk(d))
            }
        case .osImages:
            return s.limaImages.map { i in
                Entry(id: "o:\(i.url)", name: i.name, sub: "\(Bytes.format(i.size)) · \(i.fileName)", status: .ok,
                      symbol: "opticaldisc", payload: .osImage(i))
            }
        case .snapshots:
            return []
        case .jobs:
            return s.jobs.map(job).sorted(by: order)
        case .ports:
            return s.listening.map(port)
        case .checks:
            return s.checks.map(check)
        case .activity:
            let name = store.machineName(machineID)
            return store.events.filter { $0.machine == name }.map(event)
        case .actionLog:
            let name = store.machineName(machineID)
            return store.actionLog.filter { $0.machine == name }.map(action)
        }
    }

    static func event(_ e: ActivityEvent) -> Entry {
        Entry(id: "e:\(e.id)", name: e.name, sub: e.what, status: e.status, symbol: "clock.arrow.circlepath",
              trailing: Format.ago(e.at), payload: .event(e))
    }

    static func action(_ a: ActionLog.Entry) -> Entry {
        Entry(id: "a:\(a.id)", name: a.command, sub: "\(a.machine) · \(a.status == 0 ? "done" : "failed, exit \(a.status)")",
              status: a.status == 0 ? .ok : .down, symbol: "list.bullet.rectangle", trailing: Format.ago(a.at), payload: .action(a))
    }

    static func count(_ page: Page, _ s: MachineSnapshot?, store: Store, machineID: String) -> String {
        guard let s, s.reachable else { return "" }
        switch page {
        case .containers: return s.docker.isOK ? "\(s.containers.count)" : ""
        case .volumes: return s.docker.isOK ? "\(s.volumes.count)" : ""
        case .images: return s.docker.isOK ? "\(s.images.count)" : ""
        case .builds: return s.docker.isOK ? "\(s.builds.count)" : ""
        case .networks: return s.docker.isOK ? "\(s.networks.count)" : ""
        case .machines: return s.lima.isOK ? "\(s.vms.count)" : ""
        case .disks: return s.lima.isOK ? "\(s.disks.count)" : ""
        case .osImages: return s.lima.isOK ? "\(s.limaImages.count)" : ""
        case .snapshots: return s.lima.isOK ? "0" : ""
        case .jobs: return "\(s.jobs.count)"
        case .ports: return "\(s.listening.count)"
        case .checks: return s.checks.isEmpty ? "" : "\(s.checks.count)"
        case .activity, .actionLog: return ""
        }
    }
}

enum Format {
    static func ago(_ d: Date, now: Date = Date()) -> String {
        let s = Int(now.timeIntervalSince(d))
        if s < 5 { return "now" }
        if s < 60 { return "\(s) s ago" }
        if s < 3600 { return "\(s / 60) min ago" }
        if s < 86400 { return "\(s / 3600) h ago" }
        return "\(s / 86400) d ago"
    }

    static func duration(_ t: TimeInterval) -> String {
        if t < 60 { return String(format: t < 10 ? "%.1f s" : "%.0f s", t) }
        if t < 3600 { return "\(Int(t) / 60) min \(Int(t) % 60) s" }
        return "\(Int(t) / 3600) h \((Int(t) % 3600) / 60) min"
    }

    static func percent(_ v: Double) -> String { v < 10 ? String(format: "%.1f%%", v) : String(format: "%.0f%%", v) }
}
