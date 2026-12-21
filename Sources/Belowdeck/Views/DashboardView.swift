import AppKit
import BelowdeckCore
import SwiftUI

/// Where the dashboard is looking. Shared so the panel can open the dashboard on an item.
@MainActor
final class Navigation: ObservableObject {
    static let shared = Navigation()
    @Published var machineID: String = ""
    @Published var page: Page = .containers
    @Published var selected: String?
    @Published var tab: DetailTab?
}

/// The dashboard window: sidebar, list, detail.
struct DashboardView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Navigation
    @Environment(\.colorScheme) private var scheme
    @State private var pending: ActionRequest?

    var body: some View {
        let t = Theme(scheme)
        // A real split view: macOS places the window buttons itself, inside the sidebar on macOS 26
        // (a floating glass sidebar, as in Finder and Xcode) and in the title bar strip before that.
        NavigationSplitView {
            Sidebar()
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    // A real toolbar gives the window its full-height title bar, so macOS sets the
                    // window buttons in it at the system inset, the way Finder and Xcode do.
                    ToolbarItem(placement: .automatic) {
                        Button { store.refreshAll() } label: { Image(systemName: "arrow.clockwise") }
                            .help("Refresh now")
                            .accessibilityLabel("Refresh now")
                    }
                }
                .navigationSplitViewColumnWidth(min: 236, ideal: 236, max: 236)
        } content: {
            ListPane()
                .navigationSplitViewColumnWidth(392)
                .background(WindowBackdrop())
                .ignoresSafeArea(.container, edges: .top)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WindowBackdrop())
                .ignoresSafeArea(.container, edges: .top)
        }
        .navigationSplitViewStyle(.balanced)
        // No toolbar strip over the list and detail headers: they draw up to the top edge themselves.
        .toolbarBackground(.hidden, for: .windowToolbar)
        .foregroundStyle(t.fg)
        .frame(minWidth: 1180, minHeight: 700)
        .environment(\.askAction) { pending = $0 }
        .overlay { if let r = pending { confirm(r) } }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 18) }
        .onAppear {
            if nav.machineID.isEmpty || store.machine(nav.machineID) == nil { nav.machineID = store.enabledMachines.first?.id ?? "" }
            store.dashboardOpen = true
        }
        .onDisappear { store.dashboardOpen = false }
    }

    private func confirm(_ r: ActionRequest) -> some View {
        ConfirmSheet(request: r, onCancel: { pending = nil }, onConfirm: {
            pending = nil
            Task { await store.perform(r) }
        })
    }

    @ViewBuilder private var detail: some View {
        let s = store.snapshots[nav.machineID]
        if let id = nav.selected, let s,
           let e = (Entries.page(nav.page, s, store: store, machineID: nav.machineID).flatMap { [$0] + $0.children }).first(where: { $0.id == id }) {
            DetailPane(entry: e, machineID: nav.machineID, initialTab: nav.tab).id("\(nav.machineID)/\(e.id)")
        } else {
            EmptyState(symbol: nav.page.symbol, title: "Nothing selected", text: "Pick something in the list, or use ↑ and ↓, to see its details, stats and logs.")
        }
    }
}

/// Behind-window blur for the whole dashboard, with a faint tint so glass has something to refract.
struct WindowBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            VisualEffect(material: .underWindowBackground)
            LinearGradient(colors: scheme == .dark
                           ? [Color(red: 0.2, green: 0.26, blue: 0.54).opacity(0.22), .clear, Color(red: 0.43, green: 0.23, blue: 0.4).opacity(0.18)]
                           : [Color(red: 0.74, green: 0.79, blue: 0.96).opacity(0.35), .clear, Color(red: 0.95, green: 0.79, blue: 0.87).opacity(0.3)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea()
    }
}

struct ToastView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let text = store.toast {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glass(18)
                .frame(maxWidth: 520)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)).combined(with: .scale(scale: 0.96)))
                .accessibilityAddTraits(.updatesFrequently)
                .task(id: text) {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if store.toast == text { withAnimation { store.toast = nil } }
                }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Navigation
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let t = Theme(scheme)
        let s = store.snapshots[nav.machineID]
        // The rows scroll under the title bar, as in a native sidebar, and start just below the
        // window buttons: the top inset is the title bar's own height, read from the system.
        GeometryReader { geo in
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(store.config.machines) { m in machineRow(m) }
                ForEach(groups(s)) { g in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(g.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(t.fg2)
                        Spacer(minLength: 4)
                        ToolLabel(tool: g.tool, size: 10).font(.system(size: 10)).foregroundStyle(t.fg2.opacity(0.75))
                    }
                    .padding(EdgeInsets(top: 14, leading: 10, bottom: 4, trailing: 10))
                    ForEach(g.pages, id: \.self) { p in pageRow(p, s) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, geo.safeAreaInsets.top)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.never)
        .ignoresSafeArea(.container, edges: .top)
        }
    }

    private func groups(_ s: MachineSnapshot?) -> [SidebarGroup] {
        [
            SidebarGroup(title: "Apps", tool: store.dockerTool(s), pages: [.containers, .volumes, .images, .builds, .networks]),
            SidebarGroup(title: "Computers", tool: "Lima", pages: [.machines, .disks, .osImages, .snapshots]),
            SidebarGroup(title: "This machine", tool: "launchd · lsof", pages: [.jobs, .ports, .checks]),
            SidebarGroup(title: "History", tool: "", pages: [.activity, .actionLog]),
        ]
    }

    private func machineRow(_ m: Config.Machine) -> some View {
        let t = Theme(scheme)
        let on = m.id == nav.machineID
        let tag: String = {
            if !m.enabled { return "off" }
            if let s = store.snapshots[m.id], !s.reachable { return m.role == .production ? "offline" : "asleep" }
            if m.connection.isLocal { return "this Mac" }
            if m.role == .production { return "view only" }
            return m.actionsAllowed ? "" : "read only"
        }()
        return Button {
            guard m.enabled else { return }
            nav.machineID = m.id
            nav.selected = nil
        } label: {
            HStack(spacing: 9) {
                Circle().fill(t.dot(store.status(of: m))).frame(width: 8, height: 8)
                Text(m.name).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                Text(tag).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.sel)
                        .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                }
            }
            .hoverHighlight(10, active: on || !m.enabled)
            .contentShape(Rectangle())
            .opacity(m.enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .help(store.subtitle(m))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([m.name, store.status(of: m).label, tag].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func pageRow(_ p: Page, _ s: MachineSnapshot?) -> some View {
        let t = Theme(scheme)
        let on = p == nav.page
        return Button {
            nav.page = p
            nav.selected = nil
        } label: {
            HStack(spacing: 9) {
                Image(systemName: p.symbol).font(.system(size: 12.5)).frame(width: 18).symbolRenderingMode(.monochrome)
                Text(p.title).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                Text(Entries.count(p, s, store: store, machineID: nav.machineID))
                    .font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(on ? t.selFg : t.fg2)
            }
            .foregroundStyle(on ? t.selFg : t.fg)
            .padding(.horizontal, 10)
            .frame(height: 27)
            .background(on ? t.selSide : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .hoverHighlight(8, active: on)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.title), \(Entries.count(p, s, store: store, machineID: nav.machineID))")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - List

struct ListPane: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Navigation
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @State private var showStopped = true
    @State private var collapsed: Set<String> = []
    @State private var hovered: String?
    @FocusState private var searchFocused: Bool
    @FocusState private var listFocused: Bool

    var body: some View {
        let t = Theme(scheme)
        let s = store.snapshots[nav.machineID]
        let all = s.map { Entries.page(nav.page, $0, store: store, machineID: nav.machineID) } ?? []
        let rows = filtered(all)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(nav.page.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Text(subtitle(s, count: all.count)).font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1)
                        .help(nav.page == .jobs && !store.config.launchd.labels.isEmpty
                              ? "Label filters: " + store.config.launchd.labels.joined(separator: ", ") : subtitle(s, count: all.count))
                }
                Spacer(minLength: 4)
                if store.polling.contains(nav.machineID) { ProgressView().controlSize(.small) }
                Menu {
                    Toggle("Show stopped", isOn: $showStopped)
                    Button("Refresh now") { store.refreshAll() }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30).background(t.chip, in: Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Sort and filter")
            }
            .padding(.leading, 16).padding(.trailing, 14)
            .frame(height: 60)
            .padding(.top, 8)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(t.fg2).accessibilityHidden(true)
                TextField("Search \(nav.page.title.lowercased())", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .focused($searchFocused)
                    .onExitCommand { query = ""; searchFocused = false }
                    .onSubmit { if nav.selected == nil, let first = rows.first { select(first) }; listFocused = true }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(t.fg2) }
                        .buttonStyle(.plain).help("Clear search").accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(t.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(t.accent.opacity(searchFocused ? 0.55 : 0), lineWidth: 1))
            .motion(.easeOut(duration: 0.15), value: searchFocused)
            .padding(.leading, 6).padding(.trailing, 10).padding(.bottom, 8)
            .background {
                // ⌘F jumps to search, from anywhere in the window.
                Button("Search") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden()
            }

            content(s, rows: rows)
                .frame(maxHeight: .infinity, alignment: .top)

            Text(footer(s, all))
                .font(.system(size: 11)).foregroundStyle(t.fg2).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .frame(height: 34)
                .overlay(alignment: .top) { Rectangle().fill(t.line).frame(height: 0.5) }
        }
        .onChange(of: nav.page) { query = "" }
    }

    @ViewBuilder private func content(_ s: MachineSnapshot?, rows: [Entry]) -> some View {
        if let empty = emptyState(s, rows: rows) {
            empty
        } else {
            let visible = visibleRows(rows)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows) { e in
                            row(e, child: false)
                            if !e.children.isEmpty, !collapsed.contains(e.id) {
                                ForEach(e.children) { c in row(c, child: true) }
                            }
                        }
                    }
                    .padding(.leading, 6).padding(.trailing, 10).padding(.bottom, 8)
                }
                .scrollIndicators(.never)
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .onKeyPress(.downArrow) { move(1, in: visible); return .handled }
                .onKeyPress(.upArrow) { move(-1, in: visible); return .handled }
                .onKeyPress(.leftArrow) { toggleGroup(open: false, rows); return .handled }
                .onKeyPress(.rightArrow) { toggleGroup(open: true, rows); return .handled }
                .onChange(of: nav.selected) { if let id = nav.selected { withAnimation(nil) { proxy.scrollTo(id) } } }
            }
        }
    }

    /// Rows in on-screen order, with open groups' children.
    private func visibleRows(_ rows: [Entry]) -> [Entry] {
        rows.flatMap { e in [e] + (collapsed.contains(e.id) ? [] : e.children) }
    }

    private func select(_ e: Entry) {
        nav.selected = e.id
        nav.tab = nil
    }

    /// Up and down arrows move the selection, as in Finder and Mail.
    private func move(_ step: Int, in visible: [Entry]) {
        guard !visible.isEmpty else { return }
        let i = visible.firstIndex { $0.id == nav.selected }.map { $0 + step } ?? (step > 0 ? 0 : visible.count - 1)
        select(visible[min(max(i, 0), visible.count - 1)])
    }

    /// Left closes the selected group, right opens it.
    private func toggleGroup(open: Bool, _ rows: [Entry]) {
        guard let id = nav.selected, rows.contains(where: { $0.id == id && !$0.children.isEmpty }) else { return }
        if open { collapsed.remove(id) } else { collapsed.insert(id) }
    }

    private func filtered(_ all: [Entry]) -> [Entry] {
        var rows = all
        if !showStopped {
            rows = rows.compactMap { e in
                if !e.children.isEmpty {
                    var e = e
                    e.children = e.children.filter { $0.status != .idle }
                    return e.children.isEmpty ? nil : e
                }
                return e.status == .idle ? nil : e
            }
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { rows = rows.filter { $0.searchText.contains(q) } }
        return rows
    }

    private func row(_ e: Entry, child: Bool) -> some View {
        let t = Theme(scheme)
        let on = nav.selected == e.id
        let isGroup = !e.children.isEmpty
        let closed = collapsed.contains(e.id)
        return Button {
            select(e)
            listFocused = true
        } label: {
            HStack(spacing: 10) {
                if isGroup {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(t.fg2).frame(width: 10)
                        .rotationEffect(.degrees(closed ? 0 : 90))
                        .frame(width: 18, height: 30)
                        .contentShape(Rectangle())
                        .onTapGesture { if closed { collapsed.remove(e.id) } else { collapsed.insert(e.id) } }
                        .help(closed ? "Show the containers" : "Hide the containers")
                }
                ZStack(alignment: .bottomTrailing) {
                    BrandTile(brand: e.brand(services: store.snapshots[nav.machineID]?.services ?? []), fallback: e.symbol, size: 30,
                              alert: e.status == .down)
                    if nav.page != .ports {
                        Circle().fill(t.dot(e.status)).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(t.dark ? Color(white: 0.15) : Color(white: 0.97), lineWidth: 2))
                            .offset(x: 2, y: 2)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    // Long image tags reflow onto a second line instead of losing their end.
                    Text(e.sub).font(.system(size: 11)).foregroundStyle(e.status == .down ? t.redText : t.fg2)
                        .lineLimit(2).truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(e.name + "\n" + e.sub)
                if hovered == e.id, let actions = hoverActions(e) {
                    actions
                } else if !e.trailing.isEmpty {
                    Text(e.trailing).font(.system(size: 11)).monospacedDigit().foregroundStyle(t.fg2).lineLimit(1).fixedSize()
                }
            }
            .padding(.leading, child ? 40 : 10).padding(.trailing, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 46)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.sel)
                        .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                } else if hovered == e.id {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.chip.opacity(0.6))
                }
            }
            .overlay {
                if on && listFocused {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(t.accent.opacity(0.5), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(e.id)
        .onHover { hovered = $0 ? e.id : (hovered == e.id ? nil : hovered) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(e.name), \(e.status.label)")
        .accessibilityValue(e.sub)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: closed ? "Expand" : "Collapse") {
            guard isGroup else { return }
            if closed { collapsed.remove(e.id) } else { collapsed.insert(e.id) }
        }
    }

    /// Quick buttons on hover: open the port, and stop or restart when actions are on.
    private func hoverActions(_ e: Entry) -> AnyView? {
        guard case .container(let c) = e.payload else { return nil }
        let port = c.state == "running" ? c.publishedPorts.first : nil
        let canAct = store.canAct(on: nav.machineID)
        guard port != nil || canAct else { return nil }
        func small(_ symbol: String, _ help: String, danger: Bool = false, _ action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(GlassChipStyle(shape: .circle, danger: danger)).help(help).accessibilityLabel(help)
        }
        return AnyView(HStack(spacing: 4) {
            if let port {
                small("arrow.up.right", "Open port \(port) in the browser") {
                    let host: String = { if case .ssh(let h) = store.machine(nav.machineID)?.connection { return h }; return "localhost" }()
                    if let u = URL(string: "http://\(host):\(port)") { NSWorkspace.shared.open(u) }
                }
            }
            if canAct {
                if c.state == "running" {
                    small("arrow.clockwise", "Restart, asks first") { ask(.restart, c.name) }
                    small("stop.fill", "Stop, asks first", danger: true) { ask(.stop, c.name) }
                } else {
                    small("play.fill", "Start, asks first") { ask(.start, c.name) }
                }
            }
        })
    }

    @Environment(\.askAction) private var askAction

    private func ask(_ verb: Verb, _ name: String) {
        switch store.request(verb, .container(name), on: nav.machineID) {
        case .success(let r): askAction(r)
        case .failure(let d): store.toast = d.reason
        }
    }

    private func subtitle(_ s: MachineSnapshot?, count: Int) -> String {
        let machine = store.machineName(nav.machineID)
        switch nav.page {
        case .containers, .volumes, .images, .builds, .networks: return "\(store.dockerTool(s)) on \(machine)"
        case .machines, .disks, .osImages, .snapshots: return "Lima on \(machine) · limactl"
        case .jobs:
            let labels = store.config.launchd.labels
            // More than two filters read as a count; the header's tooltip lists them all.
            let filter = labels.isEmpty ? "all but Apple's" : (labels.count <= 2 ? labels.joined(separator: ", ") : "\(labels.count) label filters")
            return "launchd on \(machine) · " + filter
        case .ports: return "Listening TCP ports on \(machine) · lsof"
        case .checks: return "HTTP checks from this Mac"
        case .activity: return "Changes Belowdeck noticed on \(machine)"
        case .actionLog: return "Actions run on \(machine)"
        }
    }

    private func footer(_ s: MachineSnapshot?, _ all: [Entry]) -> String {
        guard let s else { return store.polling.contains(nav.machineID) ? "Reading…" : "Waiting for the first poll" }
        // The full error sits in the empty state above; the footer keeps to one short line.
        guard s.reachable else { return s.error.flatMap { $0.count <= 48 ? $0 : nil } ?? "Not answering" }
        let ago = Format.ago(s.updated)
        switch nav.page {
        case .containers:
            let running = s.containers.filter { $0.state == "running" }.count
            let problems = s.containers.filter { $0.status.isProblem }.count
            var f = "\(plural(s.containers.count, "container")) · \(running) running"
            if problems > 0 { f += " · \(problems) unhealthy" }
            return f + " · checked \(ago)"
        case .machines:
            return "\(plural(s.vms.count, "instance")) · \(s.vms.filter(\.isRunning).count) running · checked \(ago)"
        case .jobs:
            return "\(plural(s.jobs.count, "job")) · \(s.jobs.filter { $0.pid != nil }.count) running · checked \(ago)"
        case .images:
            return "\(plural(s.images.count, "image")) · \(Bytes.format(s.images.reduce(0) { $0 + $1.size })) · checked \(ago)"
        default:
            return "\(plural(all.count, "item")) · checked \(ago)"
        }
    }

    private func emptyState(_ s: MachineSnapshot?, rows: [Entry]) -> AnyView? {
        let machine = store.machineName(nav.machineID)
        guard let s else {
            return AnyView(EmptyState(symbol: "hourglass", title: "Reading \(machine)…", text: "The first poll takes a few seconds.", loading: true))
        }
        if !s.reachable {
            return AnyView(EmptyState(symbol: "moon.zzz", title: "\(machine) isn't answering", text: s.error ?? "",
                                      command: store.machine(nav.machineID).flatMap { m -> String? in
                                          if case .ssh(let h) = m.connection { return "ssh \(h)" }
                                          return nil
                                      },
                                      action: ("Try again", { store.refreshAll() })))
        }
        switch nav.page {
        case .containers, .volumes, .images, .builds, .networks:
            if s.docker.kind == .notRunning {
                return AnyView(EmptyState(symbol: "shippingbox", title: "Docker isn't running on \(machine)",
                                          text: "Start your Docker engine and this list fills in on the next poll. With Colima:",
                                          command: "colima start"))
            }
            if s.docker.kind == .missing {
                return AnyView(EmptyState(symbol: "shippingbox", title: "No Docker on \(machine)",
                                          text: "Install a Docker engine to run apps in containers. A light, open-source one:",
                                          command: "brew install colima docker"))
            }
        case .machines, .disks, .osImages, .snapshots:
            if s.lima.kind == .missing {
                return AnyView(EmptyState(symbol: "display", title: "No Lima on \(machine)", text: "Lima runs Linux virtual machines.",
                                          command: "brew install lima"))
            }
            if nav.page == .snapshots {
                let vz = s.vms.filter { !$0.supportsSnapshots }.map(\.name)
                return AnyView(EmptyState(symbol: "camera", title: "No snapshots",
                                          text: vz.isEmpty ? "None of your VMs has a snapshot."
                                            : "limactl snapshot works with qemu VMs only. \(vz.joined(separator: ", ")) \(vz.count == 1 ? "runs" : "run") on vz, so there is nothing to show."))
            }
        default: break
        }
        if rows.isEmpty {
            if !query.isEmpty { return AnyView(EmptyState(symbol: "magnifyingglass", title: "No matches", text: "Nothing matches “\(query)”.")) }
            let text: String
            switch nav.page {
            case .checks: text = "Add HTTP checks in Settings → Checks."
            case .activity: text = "Changes show up here as they happen: something stops, comes back or turns unhealthy."
            case .actionLog: text = "Every start, stop and restart you confirm is written here and to actions.log."
            case .jobs: text = "No launchd jobs match your label filter."
            case .disks: text = "No extra Lima disks. Create one with limactl disk create."
            default: text = "Nothing here yet."
            }
            return AnyView(EmptyState(symbol: nav.page.symbol, title: "No \(nav.page.title.lowercased())", text: text))
        }
        return nil
    }
}
