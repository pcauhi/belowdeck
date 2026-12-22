import AppKit
import BelowdeckCore
import SwiftUI

/// The grid every panel row sits on: a tile column, the text, then the right-hand status.
enum PanelGrid {
    /// Inside a card, from its edge to the tile.
    static let pad: CGFloat = 10
    static let tile: CGFloat = 28
    static let gap: CGFloat = 10
    /// Where names start, measured from the card's edge.
    static var text: CGFloat { pad + tile + gap }
    static let rowHeight: CGFloat = 44
}

/// The panel that drops down from the menu bar.
struct PanelView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openWindow) private var openWindow
    var initialDetail: String?
    var close: () -> Void = {}
    @State private var focused: String = ""
    @State private var detail: Entry?
    @State private var pending: ActionRequest?
    @State private var collapsed: Set<String> = []
    @State private var tick = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let t = Theme(scheme)
        ZStack {
            Group {
                if let detail, let fresh = refreshed(detail) {
                    PanelDetail(entry: fresh, machineID: focusedID, back: { self.detail = nil }, openDashboard: { open(fresh) })
                        .frame(height: 700)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                } else {
                    list
                        .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 1), value: detail?.id)
            .clipped()
            .padding(PanelMetrics.inset)
            .frame(width: PanelMetrics.width)
            if let r = pending {
                ConfirmSheet(request: r, onCancel: { pending = nil }, onConfirm: {
                    pending = nil
                    Task { await store.perform(r) }
                })
            }
        }
        .foregroundStyle(t.fg)
        .environment(\.askAction) { pending = $0 }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 54) }
        .background {
            // ⌘, opens Settings, as in every Mac app.
            Button("Settings") { openSettings() }.keyboardShortcut(",", modifiers: .command).hidden()
        }
        .background(SceneActionsCapture())
        .onAppear {
            store.panelOpen = true
            if let id = initialDetail, detail == nil {
                // Wait for the first snapshot, then open the requested item.
                Task {
                    for _ in 0..<40 where detail == nil {
                        if let e = find(id) { detail = e; break }
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                }
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { tick = $0 }
    }

    private var focusedID: String {
        if !focused.isEmpty, store.machine(focused)?.enabled == true { return focused }
        return store.enabledMachines.first(where: { $0.connection.isLocal })?.id ?? store.enabledMachines.first?.id ?? ""
    }

    private func find(_ id: String) -> Entry? {
        guard let s = store.snapshots[focusedID] else { return nil }
        for page in [Page.containers, .machines, .jobs, .checks] {
            if let x = Entries.page(page, s, store: store, machineID: focusedID).flatMap({ [$0] + $0.children }).first(where: { $0.id == id }) {
                return x
            }
        }
        return nil
    }

    /// Re-reads the entry from the latest snapshot so the detail stays live.
    private func refreshed(_ e: Entry) -> Entry? {
        guard let s = store.snapshots[focusedID] else { return e }
        for page in [Page.containers, .machines, .jobs, .checks] {
            for x in Entries.page(page, s, store: store, machineID: focusedID).flatMap({ [$0] + $0.children }) where x.id == e.id {
                return x
            }
        }
        return e
    }

    private func openSettings(_ pane: SettingsPane? = nil, machine: String? = nil) {
        close()
        store.openSettings(pane, machine: machine)
    }

    private func openPage(_ page: Page) {
        let nav = Navigation.shared
        nav.machineID = focusedID
        nav.page = page
        nav.selected = nil
        showDashboard()
    }

    private func open(_ e: Entry?) {
        let nav = Navigation.shared
        nav.machineID = focusedID
        if let e {
            switch e.payload {
            case .vm: nav.page = .machines
            case .job: nav.page = .jobs
            case .check: nav.page = .checks
            default: nav.page = .containers
            }
            nav.selected = e.id
        }
        showDashboard()
    }

    private func showDashboard() {
        close()
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "dashboard")
    }

    // MARK: List

    private var list: some View {
        let t = Theme(scheme)
        return VStack(spacing: PanelMetrics.inset) {
            header
            if let err = store.configError {
                Button { openSettings(.general) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(t.orange)
                        Text(err).font(.system(size: 11)).lineLimit(3).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(t.orangeBG, in: RoundedRectangle(cornerRadius: PanelMetrics.cardRadius, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open Settings")
            }
            if let m = store.machine(focusedID) {
                ScrollView {
                    MachineCard(machine: m, collapsed: $collapsed, select: { detail = $0 }, showAll: { page in openPage(page) })
                }
                .scrollIndicators(.never)
                .modifier(FadeWhenMoreBelow())
                .frame(maxHeight: 560)
                .fixedSize(horizontal: false, vertical: true)
                // The card sits outside the scroll view so its edge stays whole while its rows scroll.
                .card(PanelMetrics.cardRadius)
            } else {
                noMachines
            }
            // The other machines stay in view below the scrolling card, so they are never hidden off the end.
            ForEach(store.config.machines.filter { $0.id != focusedID }) { m in otherMachine(m) }
            Button { open(nil) } label: {
                HStack(spacing: PanelGrid.gap) {
                    Image(systemName: "macwindow").font(.system(size: 14)).frame(width: PanelGrid.tile).accessibilityHidden(true)
                    Text("Open Dashboard").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("⌘D").font(.system(size: 12)).foregroundStyle(t.fg2)
                }
                .padding(.leading, PanelGrid.pad).padding(.trailing, 14)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(PanelRowStyle(radius: PanelMetrics.cardRadius, card: true))
            .keyboardShortcut("d", modifiers: .command)
            .accessibilityLabel("Open dashboard")
            .accessibilityHint("Command D")
            footer
        }
    }

    private var noMachines: some View {
        let t = Theme(scheme)
        return VStack(spacing: 8) {
            Text("No machines are switched on").font(.system(size: 13, weight: .semibold))
            Text("Choose what Belowdeck watches in Settings.").font(.system(size: 12)).foregroundStyle(t.fg2)
            CapsuleButton(title: "Open Settings", height: 26) { openSettings(.machines) }.padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .card(PanelMetrics.cardRadius)
    }

    private var header: some View {
        let t = Theme(scheme)
        let problems = store.problemCount
        let warned = store.hostWarningLine
        var sub = problems > 0 ? plural(problems, "problem") : warned ?? "All good"
        sub += " · \(plural(store.enabledMachines.count, "machine")) · \(plural(store.itemCount, "item"))"
        if store.enabledMachines.isEmpty { sub = "Not watching anything" }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Belowdeck").font(.system(size: 15, weight: .semibold))
                Text(sub).font(.system(size: 12)).foregroundStyle(problems > 0 ? t.redText : warned != nil ? t.orangeText : t.fg2).lineLimit(1)
            }
            Spacer()
            CircleButton(symbol: "arrow.clockwise", help: "Refresh now", size: 28) { store.refreshAll() }
                .disabled(store.isDemo)
            CircleButton(symbol: "gearshape", help: "Settings… ⌘,", size: 28) { openSettings() }
        }
        .padding(.leading, PanelGrid.pad + 2).padding(.trailing, 4)
        .padding(.top, 6)
    }

    private func otherMachine(_ m: Config.Machine) -> some View {
        let t = Theme(scheme)
        let status = store.status(of: m)
        return Button {
            guard m.enabled else { openSettings(.machines, machine: m.id); return }
            focused = m.id
        } label: {
            HStack(spacing: PanelGrid.gap) {
                Image(systemName: Display.machineSymbol(name: m.name, note: m.note, isLocal: m.connection.isLocal, isProduction: m.role == .production))
                    .font(.system(size: 17)).foregroundStyle(t.fg2)
                    .frame(width: PanelGrid.tile)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if m.role == .production { LockPill(text: "View only") }
                    }
                    Text(store.summary(m)).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1).truncationMode(.tail)
                        .help(store.summary(m))
                }
                Spacer(minLength: 4)
                if m.enabled {
                    StatusDot(status: status, size: 7)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(t.fg2.opacity(0.7))
                        .accessibilityHidden(true)
                } else {
                    Text("Turn On…").font(.system(size: 11, weight: .medium)).foregroundStyle(t.accent)
                }
            }
            .padding(.leading, PanelGrid.pad).padding(.trailing, 14)
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelRowStyle(radius: PanelMetrics.cardRadius, card: true))
        .opacity(m.enabled ? 1 : 0.85)
        .help(m.enabled ? "Show \(m.name)" : "Off. Switch it on in Settings → Machines.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.name), \(m.enabled ? store.statusLabel(m) : "off"), \(store.summary(m))")
        .accessibilityAddTraits(.isButton)
    }

    private var footer: some View {
        let t = Theme(scheme)
        let m = store.machine(focusedID)
        let updated = store.snapshots[focusedID]?.updated
        let text = store.isDemo ? "Demo data"
            : store.enabledMachines.isEmpty ? "Nothing to read"
            : (updated.map { "Updated \(Format.ago($0, now: tick))" } ?? "Reading…")
        let allowed = m?.actionsAllowed == true
        return HStack(spacing: 8) {
            Text(text).lineLimit(1).help("Every \(Int(store.interval)) s while this panel is open")
            Spacer()
            Button { openSettings(.actions) } label: {
                HStack(spacing: 4) {
                    Image(systemName: allowed ? "lock.open.fill" : "lock.fill").font(.system(size: 9, weight: .semibold))
                    Text(allowed ? "Actions allowed" : (m?.role == .production ? "View only" : "Read only"))
                }
                .lineLimit(1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(allowed ? "Start, stop and restart ask first. Change in Settings → Actions." : "Change in Settings → Actions.")
        }
        .font(.system(size: 11))
        .foregroundStyle(t.fg2)
        .padding(.horizontal, PanelGrid.pad + 2)
        .frame(height: 24)
        .padding(.bottom, 2)
    }
}

/// The focused machine with its sections.
struct MachineCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    var machine: Config.Machine
    @Binding var collapsed: Set<String>
    var select: (Entry) -> Void
    var showAll: (Page) -> Void = { _ in }

    var body: some View {
        let t = Theme(scheme)
        let s = store.snapshots[machine.id]
        VStack(spacing: 0) {
            HStack(spacing: PanelGrid.gap) {
                Image(systemName: Display.machineSymbol(name: machine.name, note: machine.note,
                                                        isLocal: machine.connection.isLocal, isProduction: machine.role == .production))
                    .font(.system(size: 18)).frame(width: PanelGrid.tile)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(machine.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(store.subtitle(machine)).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1)
                }
                Spacer(minLength: 4)
                badge(s)
            }
            .padding(.horizontal, PanelGrid.pad)
            .frame(height: 50)
            if let s, s.reachable {
                sections(s)
            } else if let s {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(s.error ?? "Not answering").font(.system(size: 12)).foregroundStyle(t.fg2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    CapsuleButton(title: "Try Again", height: 24) { store.refreshAll() }
                }
                .padding(.leading, PanelGrid.text).padding(.trailing, PanelGrid.pad).padding(.bottom, 12)
            } else {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Reading \(machine.name)…").font(.system(size: 12)).foregroundStyle(t.fg2) }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, PanelGrid.text).padding(.bottom, 12)
            }
        }
        .padding(.bottom, 6)
    }

    @ViewBuilder private func badge(_ s: MachineSnapshot?) -> some View {
        let t = Theme(scheme)
        let n = s?.problems.count ?? 0
        if n > 0 {
            Text(plural(n, "problem")).font(.system(size: 11, weight: .semibold)).foregroundStyle(t.redText)
                .padding(.horizontal, 8).padding(.vertical, 3).background(t.redBG, in: Capsule()).fixedSize()
        } else if let why = store.hostWarnings[machine.id]?.text {
            Text(why).font(.system(size: 11, weight: .semibold)).foregroundStyle(t.orangeText)
                .padding(.horizontal, 8).padding(.vertical, 3).background(t.orangeBG, in: Capsule()).fixedSize()
        } else if machine.role == .production {
            LockPill(text: "View only")
        } else if s?.reachable == true {
            Text("All good").font(.system(size: 11, weight: .semibold)).foregroundStyle(t.greenText)
                .padding(.horizontal, 8).padding(.vertical, 3).background(t.greenBG, in: Capsule()).fixedSize()
        }
    }

    @ViewBuilder private func sections(_ s: MachineSnapshot) -> some View {
        let src = Set(machine.sources)
        let services = s.services
        if let name = s.selfVM, let vm = s.vms.first(where: { $0.name == name }) {
            ServerMetricsView(figures: ServerFigures(vm: vm, history: s.usage[name] == nil ? [] : store.usageHistory["\(machine.id)/\(name)"] ?? []))
        } else {
            HostMetricsView(host: s.host, history: store.hostHistory[machine.id], warning: store.hostWarnings[machine.id])
        }
        if src.contains(.lima), s.lima.kind != .missing, !s.vms.isEmpty || !s.lima.isOK {
            let rows = Entries.page(.machines, s, store: store, machineID: machine.id)
            section("Computers", count: s.vms.count, tool: "Lima", rows: rows, services: services, limit: 3, page: .machines,
                    problem: s.lima.isOK ? nil : s.lima.message)
        }
        if src.contains(.docker), s.docker.kind != .missing {
            let rows = s.containers.map(Entries.container).sorted(by: order(s))
            section("Apps", count: s.containers.count, tool: store.dockerTool(s), rows: rows, services: services, limit: 4, page: .containers,
                    problem: s.docker.isOK ? nil : (s.docker.message ?? "Docker isn't answering"))
        }
        if src.contains(.launchd), !s.jobs.isEmpty {
            let rows = s.jobs.map(Entries.job).sorted(by: Entries.order)
            section("Background jobs", count: s.jobs.count, tool: "launchd", rows: rows, services: services, limit: 3, page: .jobs, problem: nil)
        }
        if !s.checks.isEmpty {
            section("Checks", count: s.checks.count, tool: "HTTP", rows: s.checks.map(Entries.check), services: services, limit: 3, page: .checks, problem: nil)
        }
    }

    /// Problems first, then the busiest running apps.
    private func order(_ s: MachineSnapshot) -> (Entry, Entry) -> Bool {
        { a, b in
            if a.status.severity != b.status.severity { return a.status.severity < b.status.severity }
            let ca = s.stats[a.name]?.cpuPercent ?? -1, cb = s.stats[b.name]?.cpuPercent ?? -1
            if ca != cb { return ca > cb }
            return a.name < b.name
        }
    }

    private func section(_ title: String, count: Int, tool: String, rows: [Entry], services: [VMService], limit: Int, page: Page,
                         problem: String?) -> some View {
        let t = Theme(scheme)
        let closed = collapsed.contains(title)
        return VStack(spacing: 0) {
            Button {
                if closed { collapsed.remove(title) } else { collapsed.insert(title) }
            } label: {
                HStack(spacing: PanelGrid.gap) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(closed ? 0 : 90))
                        .frame(width: PanelGrid.tile)
                    HStack(spacing: 5) {
                        Text(title).lineLimit(1)
                        Text("\(count)").monospacedDigit().foregroundStyle(t.fg2.opacity(0.8))
                    }
                    Spacer(minLength: 4)
                    ToolLabel(tool: tool).font(.system(size: 11, weight: .medium))
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(t.fg2)
                .padding(.leading, PanelGrid.pad).padding(.trailing, 14)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(count)")
            .accessibilityValue(closed ? "Collapsed" : "Expanded")
            .accessibilityHint(tool)
            if !closed {
                if let problem {
                    HStack(spacing: PanelGrid.gap) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 13)).foregroundStyle(t.fg2).frame(width: PanelGrid.tile)
                        Text(problem).font(.system(size: 12)).foregroundStyle(t.fg2).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, PanelGrid.pad).frame(minHeight: 36)
                }
                ForEach(rows.prefix(limit)) { e in row(e, services: services) }
                if rows.count > limit {
                    Button { showAll(page) } label: {
                        HStack(spacing: 4) {
                            Text("Show all \(rows.count)")
                            Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
                            Spacer()
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(t.accent)
                        .padding(.leading, PanelGrid.text).padding(.trailing, PanelGrid.pad)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PanelRowStyle())
                    .padding(.horizontal, 4)
                    .help("Open \(title.lowercased()) in the dashboard")
                }
            }
        }
        .motion(.spring(response: 0.3, dampingFraction: 1), value: closed)
    }

    private func row(_ e: Entry, services: [VMService]) -> some View {
        let t = Theme(scheme)
        let (sub, meta, spark): (String, String, [Double]) = details(e)
        let down = e.status == .down
        return Button { select(e) } label: {
            HStack(spacing: PanelGrid.gap) {
                BrandTile(brand: e.brand(services: services), fallback: e.symbol, size: PanelGrid.tile, alert: down)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(sub).font(.system(size: 11)).foregroundStyle(down ? t.redText : t.fg2).lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(e.name + "\n" + e.sub)
                if Sparkline.worthShowing(spark) {
                    Sparkline(values: spark, color: down ? t.red : t.blue)
                }
                if !meta.isEmpty {
                    // A steady right column, so the graphs beside it line up from row to row.
                    Text(meta).font(.system(size: 11)).monospacedDigit().foregroundStyle(down ? t.redText : t.fg2)
                        .lineLimit(1).fixedSize()
                        .frame(minWidth: 84, alignment: .trailing)
                }
                StatusDot(status: e.status, size: 7)
            }
            .padding(.horizontal, PanelGrid.pad - 4)
            .frame(height: PanelGrid.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelRowStyle())
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(e.name), \(e.status.label)")
        .accessibilityValue([sub, meta].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint("Shows details")
        .accessibilityAddTraits(.isButton)
    }

    private func details(_ e: Entry) -> (String, String, [Double]) {
        let s = store.snapshots[machine.id]
        switch e.payload {
        case .container(let c):
            var sub = c.statusText.replacingOccurrences(of: " (healthy)", with: "").replacingOccurrences(of: " (unhealthy)", with: "")
            if c.state == "running", let h = c.health { sub += " · \(h)" }
            if let p = c.publishedPorts.first, c.state == "running" { sub += " · :\(p)" }
            if let st = s?.stats[c.name] {
                return (sub, "\(Format.percent(st.cpuPercent)) · \(Bytes.format(st.memUsed))", store.cpuHistory["\(machine.id)/\(c.name)"] ?? [])
            }
            return (sub, c.exitCode.map { "exit \($0)" } ?? "", [])
        case .vm(let v):
            let u = s?.usage[v.name]
            let meta = u.map { "\(Format.percent(min(100, $0.load1 / Double(max(v.cpus, 1)) * 100))) · \(Bytes.format($0.memUsed))" } ?? ""
            return (Display.vmLine(v, services: s?.services ?? []), meta, (store.usageHistory["\(machine.id)/\(v.name)"] ?? []).map(\.load1))
        case .job(let j):
            // The line says what it is doing; the right column gives the number (PID or exit code), once.
            let sub: String
            if j.pid != nil { sub = "Running" }
            else if j.disabled == true { sub = "Disabled" }
            else if j.lastExit > 0 { sub = "Last run failed" }
            else if j.lastExit < 0 { sub = "Stopped by a signal" }
            else { sub = "Waiting" }
            return (sub, j.pid.map { "PID \($0)" } ?? (j.lastExit == 0 ? "exit 0" : (j.lastExit > 0 ? "exit \(j.lastExit)" : "signal \(-j.lastExit)")), [])
        case .check(let c):
            return (e.sub, e.trailing, store.latencyHistory[c.name] ?? [])
        default:
            return (e.sub, e.trailing, [])
        }
    }
}

/// Rows in the panel: a soft wash on hover, a stronger one while pressed, and a ring when focused by keyboard.
struct PanelRowStyle: ButtonStyle {
    var radius: CGFloat = 8
    /// Draws the row as a card of its own (the other machines, Open Dashboard).
    var card = false

    func makeBody(configuration: Configuration) -> some View {
        PanelRow(label: configuration.label, pressed: configuration.isPressed, radius: radius, card: card)
    }
}

private struct PanelRow<Label: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isFocused) private var focused
    @State private var hover = false
    let label: Label
    let pressed: Bool
    let radius: CGFloat
    let card: Bool

    var body: some View {
        let t = Theme(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        label
            .background {
                if card { shape.fill(t.card) }
            }
            .background(shape.fill(Color.primary.opacity(pressed ? 0.10 : (hover ? 0.05 : 0))))
            .overlay {
                if card {
                    shape.strokeBorder(t.ring, lineWidth: 0.5)
                }
            }
            .contentShape(shape)
            .motion(.easeOut(duration: 0.12), value: hover)
            .onHover { hover = $0 }
    }
}

/// The detail view inside the panel: header, stats, services, logs, actions.
struct PanelDetail: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.askAction) private var askAction
    var entry: Entry
    var machineID: String
    var back: () -> Void
    var openDashboard: () -> Void
    @StateObject private var logs = LogLoader()
    @StateObject private var live = LiveStats()

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button(action: back) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        Text(store.machineName(machineID)).lineLimit(1)
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(t.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Back to \(store.machineName(machineID)) · Esc")
                .accessibilityLabel("Back to \(store.machineName(machineID))")
                Spacer()
                if let target = entry.target, let cmd = Reads.shell(target, sshHost: sshHost), shellable {
                    CircleButton(symbol: "terminal", help: "Copy shell command") { copyToPasteboard(cmd); store.toast = "Copied: \(cmd)" }
                }
                CircleButton(symbol: "sidebar.left", help: "Open in the dashboard", action: openDashboard)
            }
            .frame(height: 30)
            DetailHeader(entry: entry, sub: sub, tile: 44, services: store.snapshots[machineID]?.services ?? [])
            stats
            services
            LogBox(title: logs.source, lines: logs.lines, loading: logs.loading, error: logs.error, live: !store.isDemo)
                .frame(maxHeight: .infinity)
            buttons
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .onAppear { logs.start(entry, machineID: machineID, store: store); live.start(entry, machineID: machineID, store: store) }
        .onDisappear { logs.stop(); live.stop() }
    }

    private var sshHost: String? {
        if case .ssh(let h) = store.machine(machineID)?.connection { return h }
        return nil
    }

    private var shellable: Bool {
        switch entry.payload {
        case .container(let c): return c.state == "running"
        case .vm(let v): return v.isRunning
        default: return false
        }
    }

    private var sub: String {
        switch entry.payload {
        // The back button already names the machine, so the subtitle leaves it out.
        case .vm(let v): return ["Lima VM", v.osName?.components(separatedBy: ",").first, v.vmType].compactMap { $0 }.joined(separator: " · ")
        case .container(let c): return c.image
        default: return entry.sub
        }
    }

    // MARK: Stats

    @ViewBuilder private var stats: some View {
        let cards = statCards
        if !cards.isEmpty {
            HStack(spacing: 8) {
                ForEach(cards, id: \.label) { c in StatCard(card: c) }
            }
        }
    }

    struct Stat { var label: String; var value: String; var fraction: Double; var sub: String }

    private var statCards: [Stat] {
        let s = store.snapshots[machineID]
        switch entry.payload {
        case .vm(let v):
            guard let u = s?.usage[v.name] else { return [] }
            return [
                Stat(label: "CPU · \(v.cpus) cores", value: Format.percent(min(100, u.load1 / Double(max(v.cpus, 1)) * 100)),
                     fraction: min(1, u.load1 / Double(max(v.cpus, 1))), sub: String(format: "Load %.2f", u.load1)),
                Stat(label: "Memory · \(Bytes.format(u.memTotal))", value: Bytes.format(u.memUsed),
                     fraction: Double(u.memUsed) / Double(max(u.memTotal, 1)), sub: "\(Int(Double(u.memUsed) / Double(max(u.memTotal, 1)) * 100))% used"),
                Stat(label: "Disk · \(Bytes.format(u.diskTotal))", value: Bytes.format(u.diskUsed),
                     fraction: Double(u.diskUsed) / Double(max(u.diskTotal, 1)), sub: "\(Bytes.format(u.diskTotal - u.diskUsed)) free"),
            ]
        case .container(let c):
            guard let st = live.latest ?? s?.stats[c.name] else { return [] }
            return [
                Stat(label: "CPU", value: Format.percent(st.cpuPercent), fraction: min(1, st.cpuPercent / 100), sub: "\(st.pids) processes"),
                Stat(label: "Memory · \(Bytes.format(st.memLimit))", value: Bytes.format(st.memUsed),
                     fraction: Double(st.memUsed) / Double(max(st.memLimit, 1)), sub: "\(Int(Double(st.memUsed) / Double(max(st.memLimit, 1)) * 100))% of limit"),
                Stat(label: "Network", value: Bytes.format(st.netIn), fraction: 0, sub: "in · \(Bytes.format(st.netOut)) out"),
            ]
        default:
            return []
        }
    }

    // MARK: Services

    @ViewBuilder private var services: some View {
        if case .vm(let v) = entry.payload {
            let units = (store.snapshots[machineID]?.services ?? []).filter { $0.vm == v.name }
            ForEach(units.prefix(2)) { u in ServiceTile(unit: u) }
        }
    }

    // MARK: Buttons

    @ViewBuilder private var buttons: some View {
        let t = Theme(scheme)
        if let target = entry.target {
            HStack(spacing: 8) {
                if store.canAct(on: machineID) {
                    ForEach(actions(target), id: \.0) { title, verb, tgt in
                        Button { ask(verb, tgt) } label: {
                            Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                .frame(maxWidth: .infinity).frame(height: 34)
                        }
                        .buttonStyle(GlassChipStyle(shape: .capsule, danger: verb == .stop))
                        .help("\(title). Asks first.")
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.system(size: 10))
                        Text(store.machine(machineID)?.role == .production ? "View only: production machine"
                             : "Read only · allow actions in Settings")
                            .lineLimit(1)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(t.fg2)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(t.chip.opacity(0.6), in: Capsule())
                }
            }
        }
    }

    private func actions(_ target: Target) -> [(String, Verb, Target)] {
        switch entry.payload {
        case .vm(let v):
            if v.managedBy != nil { return [] }
            guard v.isRunning else { return [("Start VM", .start, target)] }
            var out: [(String, Verb, Target)] = []
            if let main = store.snapshots[machineID]?.services.first(where: { $0.vm == v.name && !LimaParser.isStock($0.unit) }) {
                let short = main.unit.replacingOccurrences(of: ".service", with: "")
                out.append(("Restart \(short.split(separator: "-").last.map(String.init) ?? short)", .restart, .service(vm: v.name, unit: main.unit)))
            } else {
                out.append(("Restart VM", .restart, target))
            }
            out.append(("Stop VM", .stop, target))
            return out
        case .container(let c):
            return c.state == "running" ? [("Restart", .restart, target), ("Stop", .stop, target)] : [("Start", .start, target)]
        case .job(let j):
            return j.pid != nil ? [("Restart", .restart, target), ("Stop", .stop, target)] : [("Run now", .start, target)]
        default:
            return []
        }
    }

    private func ask(_ verb: Verb, _ target: Target) {
        switch store.request(verb, target, on: machineID) {
        case .success(let r): askAction(r)
        case .failure(let d): store.toast = d.reason
        }
    }
}

struct StatCard: View {
    @Environment(\.colorScheme) private var scheme
    var card: PanelDetail.Stat

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 6) {
            Text(card.label).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1).minimumScaleFactor(0.85)
            Text(card.value).font(.system(size: 17, weight: .semibold)).monospacedDigit().lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(t.chip)
                    Capsule().fill(t.blue).frame(width: max(0, g.size.width * min(1, card.fraction)))
                }
            }
            .frame(height: 4)
            Text(card.sub).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1).minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(14)
        .accessibilityElement(children: .combine)
    }
}

struct ServiceTile: View {
    @Environment(\.colorScheme) private var scheme
    var unit: VMService

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StatusDot(status: unit.status)
                Text(unit.unit).font(.system(size: 13, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .help(unit.unit)
                Spacer(minLength: 4)
                Text(unit.stateText).font(.system(size: 12)).foregroundStyle(t.text(unit.status)).lineLimit(1).fixedSize()
            }
            HStack(alignment: .top, spacing: 8) {
                fact("PID", unit.mainPID.map(String.init) ?? "–")
                fact("Memory", unit.memory.map(Bytes.format) ?? "–")
                fact("Restarts", "\(unit.restarts)")
                fact("Since", unit.since.map(Self.shortSince) ?? "–").fixedSize()
            }
        }
        .padding(12)
        .card(14)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ k: String, _ v: String) -> some View {
        let t = Theme(scheme)
        return VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 11)).foregroundStyle(t.fg2)
            Text(v).font(.system(size: 12)).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Fri 2026-12-18 18:17:11 AEDT" → "18 Dec 18:17"
    static func shortSince(_ s: String) -> String {
        let f = s.split(separator: " ")
        guard f.count >= 3 else { return s }
        let date = f[1].split(separator: "-")
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard date.count == 3, let m = Int(date[1]), (1...12).contains(m), let d = Int(date[2]) else { return s }
        return "\(d) \(months[m - 1]) \(f[2].prefix(5))"
    }
}

/// A soft bottom edge on a scroll view, only while more content waits below, instead of a hard cut through a row.
struct FadeWhenMoreBelow: ViewModifier {
    @State private var moreBelow = false

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentSize.height - g.contentOffset.y - g.containerSize.height > 4
                } action: { _, more in moreBelow = more }
                .mask(VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(moreBelow ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                })
        } else {
            content
        }
    }
}
