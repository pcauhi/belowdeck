import AppKit
import BelowdeckCore
import SwiftUI

enum DetailTab: String, CaseIterable, Identifiable {
    case info = "Info", stats = "Stats", logs = "Logs", terminal = "Terminal", files = "Files"
    var id: String { rawValue }
}

extension Entry {
    var tabs: [DetailTab] {
        switch payload {
        case .container, .vm: return [.info, .stats, .logs, .terminal, .files]
        case .job: return [.info, .stats, .logs]
        case .service: return [.info, .logs]
        case .check: return [.info, .stats]
        default: return [.info]
        }
    }

    var defaultTab: DetailTab {
        if case .container(let c) = payload, c.state == "running" { return .stats }
        return .info
    }
}

/// The right-hand pane of the dashboard.
struct DetailPane: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.askAction) private var askAction
    var entry: Entry
    var machineID: String
    var initialTab: DetailTab?

    @State private var tab: DetailTab = .info
    @State private var logUnit: String? = nil
    @StateObject private var logs = LogLoader()
    @StateObject private var live = LiveStats()

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 0) {
            toolbar.frame(height: 60)
            DetailHeader(entry: entry, sub: headerSub, services: store.snapshots[machineID]?.services ?? [])
            if entry.tabs.count > 1 {
                TabStrip(tabs: entry.tabs, selection: $tab).padding(.top, 16).padding(.bottom, 14)
            } else {
                Spacer().frame(height: 18)
            }
            Group {
                switch tab {
                case .info: ScrollView { InfoTab(entry: entry, machineID: machineID, showLogs: { unit in logUnit = unit; tab = .logs }) }
                case .stats: ScrollView { StatsTab(entry: entry, machineID: machineID, live: live) }
                case .logs: logsTab
                case .terminal, .files: ScrollView { LaterTab(tab: tab, entry: entry, machineID: machineID) }
                }
            }
            .id(tab)
            .transition(.opacity)
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .motion(.easeOut(duration: 0.16), value: tab)
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .foregroundStyle(t.fg)
        .onAppear { tab = initialTab ?? entry.defaultTab; startTab() }
        .onChange(of: entry.id) { tab = entry.defaultTab; logUnit = nil; startTab() }
        .onChange(of: tab) { startTab() }
        .onChange(of: logUnit) { startTab() }
        .onDisappear { logs.stop(); live.stop() }
    }

    private func startTab() {
        if tab == .logs {
            var e = entry
            if let unit = logUnit, case .vm(let v) = entry.payload,
               let svc = store.snapshots[machineID]?.services.first(where: { $0.vm == v.name && $0.unit == unit }) {
                e = Entry(id: svc.id, name: svc.unit, sub: "", status: svc.status, symbol: "gearshape", payload: .service(svc))
            }
            logs.start(e, machineID: machineID, store: store)
        } else { logs.stop() }
        if tab == .stats { live.start(entry, machineID: machineID, store: store) } else { live.stop() }
    }

    private var headerSub: String {
        switch entry.payload {
        case .container(let c):
            var s = "\(c.image) · \(c.statusText.replacingOccurrences(of: " (healthy)", with: "").replacingOccurrences(of: " (unhealthy)", with: ""))"
            if let h = c.health, c.state == "running" { s += " · \(h)" }
            return s
        case .vm(let v):
            var parts = ["Lima VM"]
            if let os = v.osName?.components(separatedBy: ",").first { parts.append(os) }
            parts.append(v.vmType)
            parts.append(store.machineName(machineID))
            return parts.joined(separator: " · ")
        case .project(_, let cs): return "Compose project · \(plural(cs.count, "container")) · \(store.machineName(machineID))"
        case .job(let j): return "launchd job · \(j.pid.map { "PID \($0)" } ?? "not running") · \(store.machineName(machineID))"
        case .service(let s): return "systemd unit in \(s.vm) · \(s.stateText)"
        case .port(let p): return "\(p.command) · PID \(p.pid) · \(p.user)"
        case .check(let c): return c.url
        default: return entry.sub
        }
    }

    // MARK: Toolbar

    @ViewBuilder private var toolbar: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            ForEach(links, id: \.0) { title, url in
                CapsuleButton(title: title, symbol: "arrow.up.right", help: "Open \(url.absoluteString) in the browser") { NSWorkspace.shared.open(url) }
            }
            if let shell = Reads.shell(entry.target ?? .job(""), sshHost: sshHost), entry.target != nil, isShellable {
                CapsuleButton(title: "Copy shell command", symbol: "terminal", help: shell) {
                    copyToPasteboard(shell)
                    store.toast = "Copied: \(shell)"
                }
            }
            if let target = entry.target {
                if store.canAct(on: machineID) {
                    ForEach(verbs, id: \.self) { verb in
                        CapsuleButton(title: verbTitle(verb), danger: verb == .stop, help: "\(verbTitle(verb)) \(entry.name). Asks first.") { ask(verb, target) }
                    }
                } else if store.machine(machineID)?.role == .production {
                    LockPill(text: "View only").help("Production machines are view only")
                } else {
                    Button { store.openSettings(.actions) } label: { LockPill(text: "Read only") }
                        .buttonStyle(.plain)
                        .help("Allow start, stop and restart for this machine in Settings → Actions")
                }
            }
        }
        .glassGroup(spacing: 8)
    }

    private var isShellable: Bool {
        switch entry.payload {
        case .container(let c): return c.state == "running"
        case .vm(let v): return v.isRunning
        default: return false
        }
    }

    private var sshHost: String? {
        if case .ssh(let h) = store.machine(machineID)?.connection { return h }
        return nil
    }

    /// "Open :8025" for published ports on this Mac.
    private var links: [(String, URL)] {
        switch entry.payload {
        case .container(let c) where c.state == "running":
            let host = sshHost ?? "localhost"
            return c.publishedPorts.prefix(1).compactMap { p in URL(string: "http://\(host):\(p)").map { ("Open :\(p)", $0) } }
        case .port(let p):
            let host = sshHost ?? "localhost"
            return URL(string: "http://\(host):\(p.port)").map { [("Open :\(p.port)", $0)] } ?? []
        case .check(let c):
            return URL(string: c.url).map { [("Open", $0)] } ?? []
        default: return []
        }
    }

    private var verbs: [Verb] {
        switch entry.payload {
        case .container(let c): return c.state == "running" ? [.restart, .stop] : [.start]
        case .vm(let v): return v.managedBy != nil ? [] : (v.isRunning ? [.restart, .stop] : [.start])
        case .service(let s): return s.activeState == "active" ? [.restart, .stop] : [.start]
        case .job(let j): return j.pid != nil ? [.restart, .stop] : [.start]
        default: return []
        }
    }

    private func verbTitle(_ v: Verb) -> String {
        switch entry.payload {
        case .vm: return v == .stop ? "Stop VM" : (v == .start ? "Start VM" : "Restart VM")
        case .job: return v == .start ? "Run now" : v.title
        default: return v.title
        }
    }

    private func ask(_ verb: Verb, _ target: Target) {
        switch store.request(verb, target, on: machineID) {
        case .success(let r): askAction(r)
        case .failure(let d): store.toast = d.reason
        }
    }

    // MARK: Logs

    @ViewBuilder private var logsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .vm(let v) = entry.payload {
                let units = store.snapshots[machineID]?.services.filter { $0.vm == v.name } ?? []
                if !units.isEmpty {
                    Picker("", selection: $logUnit) {
                        Text("Host agent").tag(String?.none)
                        ForEach(units) { u in Text(u.unit.replacingOccurrences(of: ".service", with: "")).tag(Optional(u.unit)) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            LogBox(title: logs.source, lines: logs.lines, loading: logs.loading, error: logs.error, live: !store.isDemo)
        }
    }
}

/// Segmented pill tabs, as in the design. ⌘1 to ⌘5 switch tabs; the pill slides to the new tab.
struct TabStrip: View {
    @Environment(\.colorScheme) private var scheme
    @Namespace private var pill
    @State private var hovered: DetailTab?
    var tabs: [DetailTab]
    @Binding var selection: DetailTab

    var body: some View {
        let t = Theme(scheme)
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element) { i, tab in
                let on = tab == selection
                Button { selection = tab } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundStyle(on || hovered == tab ? t.fg : t.fg2)
                        .lineLimit(1)
                        .padding(.horizontal, 16).padding(.vertical, 5)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.tab)
                                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                .help("\(tab.rawValue) · ⌘\(i + 1)")
                .onHover { hovered = $0 ? tab : (hovered == tab ? nil : hovered) }
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(t.chip, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .motion(.spring(response: 0.3, dampingFraction: 1), value: selection)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}

// MARK: - Info

struct InfoTab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    var entry: Entry
    var machineID: String
    var showLogs: (String) -> Void

    private let columns = [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let cards = cardsFor()
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(cards, id: \.0) { title, rows in InfoCard(title: title, rows: rows) }
            }
            extra
        }
    }

    private var snap: MachineSnapshot? { store.snapshots[machineID] }

    @ViewBuilder private var extra: some View {
        switch entry.payload {
        case .vm(let v):
            let units = snap?.services.filter { $0.vm == v.name } ?? []
            if v.isRunning {
                ServicesCard(vm: v.name, units: units, machineID: machineID, showLogs: showLogs)
            }
            if !v.supportsSnapshots {
                NoteCard(symbol: "camera", title: "Snapshots · none",
                         text: "limactl snapshot works with the qemu VM type only. \(v.name) runs on \(v.vmType), so Belowdeck shows none.")
            }
        case .project(_, let cs):
            InfoCard(title: "Containers", rows: cs.map { KV(k: $0.service ?? $0.name, v: "\($0.image) · \($0.statusText)") })
        default:
            EmptyView()
        }
    }

    private func cardsFor() -> [(String, [KV])] {
        switch entry.payload {
        case .container(let c):
            var a = [KV(k: "Image", v: c.image), KV(k: "State", v: c.statusText), KV(k: "Health", v: c.health ?? "No health check"),
                     KV(k: "Created", v: c.runningFor.isEmpty ? c.createdAt : c.runningFor), KV(k: "Command", v: c.command, mono: true)]
            if let s = snap?.stats[c.name] { a.insert(KV(k: "Memory", v: "\(Bytes.format(s.memUsed)) of \(Bytes.format(s.memLimit))"), at: 3) }
            var b = [KV(k: "Ports", v: c.ports.isEmpty ? "None" : c.ports.map(\.display).joined(separator: ", ")),
                     KV(k: "Networks", v: c.networks.joined(separator: ", ")),
                     KV(k: "Mounts", v: c.mounts.isEmpty ? "None" : c.mounts.joined(separator: ", "))]
            if let p = c.project { b.append(KV(k: "Compose", v: "\(p) · \(c.service ?? "")")) }
            b.append(KV(k: "Size", v: c.size.isEmpty ? "–" : c.size))
            b.append(KV(k: "ID", v: c.id, mono: true))
            return [("Container", a), ("Wiring", b)]
        case .project(let name, let cs):
            let running = cs.filter { $0.state == "running" }.count
            let ports = cs.flatMap(\.publishedPorts).map(String.init).joined(separator: ", ")
            return [("Project", [KV(k: "Name", v: name), KV(k: "Containers", v: "\(cs.count) · \(running) running"),
                                 KV(k: "Problems", v: "\(cs.filter { $0.status.isProblem }.count)"),
                                 KV(k: "Ports", v: ports.isEmpty ? "None" : ports)])]
        case .vm(let v):
            let u = snap?.usage[v.name]
            let disks = snap?.disks.filter { $0.instance == v.name }.map(\.name) ?? []
            return [
                ("Machine", [KV(k: "CPUs", v: "\(v.cpus)"),
                             KV(k: "Memory", v: Bytes.format(v.memory) + (u.map { " · \(Bytes.format($0.memUsed)) used" } ?? "")),
                             KV(k: "Disk", v: Bytes.format(v.disk) + (u.map { " · \(Bytes.format($0.diskUsed)) used" } ?? "")),
                             KV(k: "Image", v: v.osName ?? (v.image.map { ($0 as NSString).lastPathComponent } ?? "–")),
                             KV(k: "VM type", v: v.vmType == "vz" ? "vz (Apple Virtualization)" : v.vmType)]
                            + (v.managedBy.map { [KV(k: "Managed by", v: "\($0): use \($0.lowercased()) start and stop")] } ?? [])),
                ("Isolation", [KV(k: "Host mounts", v: v.mounts.isEmpty ? "None" : v.mounts.joined(separator: ", ")),
                               KV(k: "Network", v: v.hostLoopback == false ? "NAT, no host access" : "NAT"),
                               KV(k: "Port forwards", v: v.portForwards.isEmpty ? (v.plain ? "None" : "Automatic") : v.portForwards.joined(separator: ", ")),
                               KV(k: "Extra disks", v: disks.isEmpty ? "None" : disks.joined(separator: ", ")),
                               KV(k: "Directory", v: Display.homePath(v.dir), mono: true)]),
            ]
        case .service(let s):
            return [("Unit", [KV(k: "Unit", v: s.unit, mono: true), KV(k: "Description", v: s.description), KV(k: "State", v: s.stateText),
                              KV(k: "PID", v: s.mainPID.map(String.init) ?? "–"), KV(k: "Memory", v: s.memory.map(Bytes.format) ?? "–"),
                              KV(k: "Restarts", v: "\(s.restarts)"), KV(k: "Since", v: s.since ?? "–")])]
        case .job(let j):
            return [("Job", [KV(k: "Label", v: j.label, mono: true), KV(k: "PID", v: j.pid.map(String.init) ?? "Not running"),
                             KV(k: "Last exit", v: j.lastExit == 0 ? "0 (fine)" : (j.lastExit < 0 ? "signal \(-j.lastExit)" : "\(j.lastExit)")),
                             KV(k: "Enabled", v: j.disabled == true ? "No" : "Yes")])]
        case .volume(let v):
            return [("Volume", [KV(k: "Name", v: v.name, mono: true), KV(k: "Driver", v: v.driver), KV(k: "Compose", v: v.project ?? "–"),
                                KV(k: "Size", v: v.size ?? "–"), KV(k: "Mountpoint", v: v.mountpoint, mono: true)])]
        case .image(let i):
            return [("Image", [KV(k: "Reference", v: i.reference, mono: true), KV(k: "ID", v: i.id, mono: true),
                               KV(k: "Size", v: Bytes.format(i.size)), KV(k: "Created", v: i.created),
                               KV(k: "Containers", v: i.containers.map(String.init) ?? "–")])]
        case .network(let n):
            let members = snap?.containers.filter { $0.networks.contains(n.name) }.map(\.name) ?? []
            return [("Network", [KV(k: "Name", v: n.name), KV(k: "Driver", v: n.driver), KV(k: "Scope", v: n.scope),
                                 KV(k: "Internal", v: n.internal ? "Yes" : "No"), KV(k: "ID", v: n.id, mono: true)]),
                    ("Containers", members.isEmpty ? [KV(k: "None", v: "")] : members.prefix(8).map { KV(k: "", v: $0) })]
        case .build(let b):
            return [("Build", [KV(k: "Name", v: b.name), KV(k: "Status", v: b.status),
                               KV(k: "Took", v: b.duration.map(Format.duration) ?? "–"),
                               KV(k: "Steps", v: "\(b.totalSteps) · \(b.cachedSteps) cached"),
                               KV(k: "Started", v: b.created.map { Format.ago($0) } ?? "–"), KV(k: "Ref", v: b.ref, mono: true)])]
        case .disk(let d):
            return [("Disk", [KV(k: "Name", v: d.name), KV(k: "Size", v: Bytes.format(d.size)), KV(k: "Format", v: d.format),
                              KV(k: "Used by", v: d.instance ?? "Nothing"), KV(k: "Directory", v: Display.homePath(d.dir), mono: true)])]
        case .osImage(let i):
            return [("OS image", [KV(k: "Name", v: i.name), KV(k: "File", v: i.fileName, mono: true), KV(k: "Size", v: Bytes.format(i.size)),
                                  KV(k: "Published", v: i.lastModified.isEmpty ? "–" : i.lastModified), KV(k: "Source", v: i.url, mono: true)])]
        case .port(let p):
            return [("Port", [KV(k: "Port", v: "\(p.port)"), KV(k: "Program", v: p.command), KV(k: "PID", v: "\(p.pid)"),
                              KV(k: "User", v: p.user),
                              KV(k: "Listens on", v: p.address == "*" ? "All interfaces" : (p.isLocalOnly ? "\(p.address) (this Mac only)" : p.address))])]
        case .check(let c):
            return [("Check", [KV(k: "URL", v: c.url, mono: true), KV(k: "Expect", v: "\(c.expected)"),
                               KV(k: "Last answer", v: c.code.map(String.init) ?? (c.error ?? "None")),
                               KV(k: "Latency", v: c.latencyMs.map { "\($0) ms" } ?? "–"), KV(k: "Checked", v: Format.ago(c.at))])]
        case .event(let e):
            return [("Change", [KV(k: "What", v: e.name), KV(k: "Now", v: e.what), KV(k: "Machine", v: e.machine), KV(k: "When", v: Format.ago(e.at))])]
        case .action(let a):
            return [("Action", [KV(k: "Command", v: a.command, mono: true), KV(k: "Machine", v: a.machine),
                                KV(k: "Result", v: a.status == 0 ? "Done" : "Exit \(a.status)"), KV(k: "When", v: Format.ago(a.at)),
                                KV(k: "Output", v: a.output.isEmpty ? "–" : a.output, mono: true)])]
        }
    }
}

/// "Services inside the VM", with restart buttons when actions are on.
struct ServicesCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.askAction) private var askAction
    var vm: String
    var units: [VMService]
    var machineID: String
    var showLogs: (String) -> Void

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 0) {
            Text("Services inside the VM").font(.system(size: 12, weight: .semibold)).foregroundStyle(t.fg2).padding(.top, 12).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            if units.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading systemd inside the VM…").font(.system(size: 12)).foregroundStyle(t.fg2)
                }
                .frame(height: 38)
            }
            ForEach(Array(units.enumerated()), id: \.element.id) { i, u in
                HStack(spacing: 10) {
                    Circle().fill(t.dot(u.status)).frame(width: 8, height: 8).accessibilityLabel(u.status.label)
                    Text(u.unit).font(.system(size: 13, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(u.description.isEmpty ? u.unit : "\(u.unit)\n\(u.description)")
                    Text(u.stateText).font(.system(size: 12)).foregroundStyle(t.text(u.status)).lineLimit(1).fixedSize()
                    Text(meta(u)).font(.system(size: 12)).foregroundStyle(t.fg2).monospacedDigit().lineLimit(1).fixedSize()
                    HStack(spacing: 4) {
                        Button { showLogs(u.unit) } label: { Image(systemName: "text.alignleft").frame(width: 24, height: 24) }
                            .buttonStyle(GlassChipStyle(shape: .circle)).help("Logs for \(u.unit)").accessibilityLabel("Logs for \(u.unit)")
                        if store.canAct(on: machineID) {
                            Button {
                                if case .success(let r) = store.request(.restart, .service(vm: vm, unit: u.unit), on: machineID) { askAction(r) }
                            } label: { Image(systemName: "arrow.clockwise").frame(width: 24, height: 24) }
                                .buttonStyle(GlassChipStyle(shape: .circle)).help("Restart \(u.unit). Asks first.")
                                .accessibilityLabel("Restart \(u.unit)")
                        }
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
                .frame(minHeight: 40)
                .overlay(alignment: .bottom) { if i < units.count - 1 { Rectangle().fill(t.line).frame(height: 0.5) } }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .card(16)
    }

    private func meta(_ u: VMService) -> String {
        var parts: [String] = []
        if let pid = u.mainPID { parts.append("PID \(pid)") }
        if let m = u.memory { parts.append(Bytes.format(m)) }
        if u.restarts > 0 { parts.append("\(u.restarts) restarts") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Stats

struct StatsTab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    var entry: Entry
    var machineID: String
    @ObservedObject var live: LiveStats

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 12) {
            switch entry.payload {
            case .container(let c):
                if c.state != "running" {
                    NoteCard(symbol: "pause.circle", title: "Not running", text: "Stats appear while the container runs.")
                } else {
                    let s = live.latest ?? store.snapshots[machineID]?.stats[c.name]
                    LazyVGrid(columns: columns, spacing: 12) {
                        GraphCard(label: "CPU", sub: "of the VM's cores", value: Format.percent(live.cpu.last ?? s?.cpuPercent ?? 0),
                                  values: live.cpu, color: t.blue)
                        GraphCard(label: "Memory", sub: s.map { "limit \(Bytes.format($0.memLimit))" } ?? "",
                                  value: Bytes.format(Int64(live.mem.last ?? Double(s?.memUsed ?? 0))),
                                  values: live.mem, color: t.purple, ceiling: s.map { Double($0.memLimit) })
                        GraphCard(label: "Network", sub: "\(Bytes.rate(live.netOut.last ?? 0)) out",
                                  value: "\(Bytes.rate(live.netIn.last ?? 0)) in", values: live.netIn, second: live.netOut,
                                  color: t.teal, secondColor: t.orange)
                        GraphCard(label: "Disk", sub: "\(Bytes.rate(live.diskRead.last ?? 0)) read",
                                  value: "\(Bytes.rate(live.diskWrite.last ?? 0)) write", values: live.diskWrite, color: t.orange)
                    }
                    Facts(items: [("Health", c.health ?? "No check"), ("Processes", s.map { "\($0.pids)" } ?? "–"),
                                  ("Ports", c.ports.isEmpty ? "None" : c.ports.map(\.display).joined(separator: ", ")),
                                  ("Image", c.image)])
                    Footnote(text: store.isDemo ? "Live from docker stats · every 2 s while this tab is open"
                             : (live.cpu.isEmpty ? "Reading docker stats…" : "Live from docker stats · every 2 s while this tab is open"))
                }
            case .vm(let v):
                let h = store.usageHistory["\(machineID)/\(v.name)"] ?? []
                let u = h.last
                LazyVGrid(columns: columns, spacing: 12) {
                    GraphCard(label: "Load", sub: "\(v.cpus) CPUs", value: String(format: "%.2f", u?.load1 ?? 0),
                              values: h.map(\.load1), color: t.blue)
                    GraphCard(label: "Memory", sub: "of \(Bytes.format(u?.memTotal ?? v.memory))", value: Bytes.format(u?.memUsed ?? 0),
                              values: h.map { Double($0.memUsed) }, color: t.purple, ceiling: Double(u?.memTotal ?? v.memory))
                    GraphCard(label: "Disk", sub: "of \(Bytes.format(u?.diskTotal ?? v.disk))", value: Bytes.format(u?.diskUsed ?? 0),
                              values: h.map { Double($0.diskUsed) }, color: t.orange, ceiling: Double(u?.diskTotal ?? v.disk))
                    let units = store.snapshots[machineID]?.services.filter { $0.vm == v.name } ?? []
                    GraphCard(label: "Services", sub: "memory", value: Bytes.format(units.compactMap(\.memory).reduce(0, +)),
                              values: h.map { _ in Double(units.compactMap(\.memory).reduce(0, +)) }, color: t.teal)
                }
                Footnote(text: v.isRunning ? "Read inside the VM on each poll · \(h.count) samples" : "The VM is stopped")
            case .job(let j):
                if j.pid == nil {
                    NoteCard(symbol: "moon.zzz", title: "Not running now", text: "Stats appear while the job's process runs.")
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        GraphCard(label: "CPU", sub: "PID \(j.pid ?? 0)", value: Format.percent(live.cpu.last ?? 0), values: live.cpu, color: t.blue)
                        GraphCard(label: "Memory", sub: "resident", value: Bytes.format(live.rss ?? 0), values: live.mem, color: t.purple)
                    }
                    Footnote(text: "Live from ps · every 2 s while this tab is open")
                }
            case .check(let c):
                let h = store.latencyHistory[c.name] ?? []
                LazyVGrid(columns: columns, spacing: 12) {
                    GraphCard(label: "Latency", sub: "last \(h.count) checks", value: c.latencyMs.map { "\($0) ms" } ?? "–", values: h, color: t.blue)
                }
            default:
                EmptyView()
            }
        }
    }
}

struct Facts: View {
    @Environment(\.colorScheme) private var scheme
    var items: [(String, String)]

    var body: some View {
        let t = Theme(scheme)
        HStack(alignment: .top, spacing: 12) {
            ForEach(items, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 2) {
                    Text(k).font(.system(size: 11)).foregroundStyle(t.fg2)
                    Text(v).font(.system(size: 13, weight: .medium)).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true).help(v)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .card(16)
    }
}

struct Footnote: View {
    @Environment(\.colorScheme) private var scheme
    var text: String
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme(scheme).fg2).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - v0.3

struct LaterTab: View {
    @EnvironmentObject var store: Store
    var tab: DetailTab
    var entry: Entry
    var machineID: String

    var body: some View {
        let host: String? = { if case .ssh(let h) = store.machine(machineID)?.connection { return h }; return nil }()
        let cmd = entry.target.flatMap { Reads.shell($0, sshHost: host) }
        VStack(alignment: .leading, spacing: 12) {
            NoteCard(symbol: tab == .terminal ? "terminal" : "folder",
                     title: tab == .terminal ? "Terminal arrives in v0.3" : "Files arrive in v0.3",
                     text: tab == .terminal
                        ? "A shell inside \(entry.name), right here. Until then, copy the command and paste it into your terminal."
                        : "Browse and download files from \(entry.name). Until then, open a shell and use ls and cat.")
            if let cmd {
                HStack(spacing: 10) {
                    Text(cmd).font(.system(size: 12, design: .monospaced)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CapsuleButton(title: "Copy", symbol: "doc.on.doc") { copyToPasteboard(cmd); store.toast = "Copied" }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .card(14)
            }
        }
    }
}
