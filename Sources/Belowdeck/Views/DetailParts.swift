import AppKit
import BelowdeckCore
import SwiftUI

// MARK: - Asking for an action

private struct AskActionKey: EnvironmentKey {
    static let defaultValue: (ActionRequest) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Opens the confirm sheet of the window this view lives in.
    var askAction: (ActionRequest) -> Void {
        get { self[AskActionKey.self] }
        set { self[AskActionKey.self] = newValue }
    }
}

/// The confirm sheet: what will happen, the exact command, and where it runs.
struct ConfirmSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    var request: ActionRequest
    var onCancel: () -> Void
    var onConfirm: () -> Void

    var body: some View {
        let t = Theme(scheme)
        let danger = request.verb == .stop
        ZStack {
            Color.black.opacity(shown ? (t.dark ? 0.38 : 0.18) : 0).ignoresSafeArea().onTapGesture(perform: onCancel)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: danger ? "stop.fill" : (request.verb == .start ? "play.fill" : "arrow.clockwise"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(danger ? t.red : t.orangeText)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                    .background((danger ? t.redBG : t.orangeBG), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(request.title).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(request.detail).font(.system(size: 12)).foregroundStyle(t.fg2).fixedSize(horizontal: false, vertical: true)
                Text(request.command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(t.logFG)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(t.logBG, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack(spacing: 8) {
                    Button(action: onCancel) {
                        Text("Cancel").frame(maxWidth: .infinity).frame(height: 34)
                    }
                    .buttonStyle(GlassChipStyle(shape: .capsule))
                    .keyboardShortcut(.cancelAction)
                    Button(action: onConfirm) {
                        Text(request.verb.title).fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 34)
                            .foregroundStyle(danger ? Color.white : Color.black.opacity(0.85))
                            .background(danger ? t.red : Color.orange, in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .help("\(request.verb.title) · Return")
                }
                .font(.system(size: 13))
                .padding(.top, 4)
            }
            .padding(22)
            .frame(width: 360)
            .glass(22)
            .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
            // Materialise: the sheet grows out of a soft blur rather than just fading in.
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .opacity(shown ? 1 : 0)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 1)) { shown = true } }
    }
}

// MARK: - Header

struct DetailHeader: View {
    @Environment(\.colorScheme) private var scheme
    var entry: Entry
    var sub: String
    var tile: CGFloat = 46
    /// The machine's VM services, so a VM shows the mark of what runs in it.
    var services: [VMService] = []

    var body: some View {
        let t = Theme(scheme)
        HStack(spacing: 12) {
            BrandTile(brand: entry.brand(services: services), fallback: entry.symbol, size: tile, alert: entry.status == .down)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.system(size: 20, weight: .bold)).lineLimit(1).truncationMode(.middle)
                Text(sub).font(.system(size: 12)).foregroundStyle(t.fg2).lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatePill(status: entry.status, text: pillText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var pillText: String {
        switch entry.payload {
        case .container(let c):
            if c.state == "running" { return c.health == "unhealthy" ? "Unhealthy" : (c.health == "starting" ? "Starting" : "Running") }
            if c.state == "exited" { return c.exitCode.map { "Exited \($0)" } ?? "Exited" }
            return c.state.capitalized
        case .vm(let v): return v.state
        case .job(let j): return j.pid != nil ? "Running" : (j.lastExit > 0 ? "Failed" : "Waiting")
        case .check(let c): return c.code.map { "\($0)" } ?? "No answer"
        case .service(let s): return s.activeState.capitalized
        case .project(_, let cs): return "\(cs.filter { $0.state == "running" }.count) of \(cs.count) up"
        default: return entry.status == .idle ? "Not in use" : (entry.status == .ok ? "In use" : entry.status.label)
        }
    }
}

// MARK: - Key/value cards

struct KV: Hashable {
    var k: String
    var v: String
    var mono = false
}

struct InfoCard: View {
    @Environment(\.colorScheme) private var scheme
    var title: String
    var rows: [KV]

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.fg2).padding(.top, 12).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                // Values reflow onto more lines instead of being cut; the label stays on the first line.
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(r.k).font(.system(size: 12)).foregroundStyle(t.fg2).frame(width: 96, alignment: .leading).lineLimit(1)
                    Text(r.v)
                        .font(r.mono ? .system(size: 12, design: .monospaced) : .system(size: 13))
                        .lineLimit(r.mono ? 4 : 3).truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(r.v)
                }
                .padding(.vertical, 9)
                .frame(minHeight: 34)
                .overlay(alignment: .bottom) { if i < rows.count - 1 { Rectangle().fill(t.line).frame(height: 0.5) } }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(16)
    }
}

/// A card with an icon, a title and one or two lines of plain explanation.
struct NoteCard: View {
    @Environment(\.colorScheme) private var scheme
    var symbol: String
    var title: String
    var text: String

    var body: some View {
        let t = Theme(scheme)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(t.fg2).frame(width: 22).padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(t.fg2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .card(16)
        .accessibilityElement(children: .combine)
    }
}

/// A big centred empty state for a whole list or page.
struct EmptyState: View {
    @Environment(\.colorScheme) private var scheme
    var symbol: String
    var title: String
    var text: String
    var command: String? = nil
    /// Shows a spinner in place of the symbol while something is on its way.
    var loading = false
    var action: (String, () -> Void)? = nil
    @EnvironmentObject private var store: Store

    var body: some View {
        let t = Theme(scheme)
        VStack(spacing: 10) {
            Group {
                if loading { ProgressView().controlSize(.regular) }
                else { Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(t.fg2) }
            }
            .frame(height: 36)
            .accessibilityHidden(!loading)
            Text(title).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
            if !text.isEmpty {
                // No vertical fixedSize here: the split view measures columns at tiny widths, and a
                // fixed-height wrap there would make the whole window's content taller than the window.
                Text(text).font(.system(size: 12)).foregroundStyle(t.fg2).multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            if let command {
                HStack(spacing: 8) {
                    Text(command).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    Button { copyToPasteboard(command); store.toast = "Copied: \(command)" } label: {
                        Image(systemName: "doc.on.doc").font(.system(size: 11))
                    }
                    .buttonStyle(.plain).foregroundStyle(t.fg2).help("Copy").accessibilityLabel("Copy \(command)")
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(t.chip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            if let action {
                CapsuleButton(title: action.0, symbol: "arrow.clockwise", action: action.1).padding(.top, 4)
            }
        }
        .frame(maxWidth: 300)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Logs

struct LogBox: View {
    @Environment(\.colorScheme) private var scheme
    var title: String
    var lines: [LogLine]
    var loading: Bool
    var error: String?
    var live: Bool

    var body: some View {
        let t = Theme(scheme)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer()
                if loading { ProgressView().controlSize(.mini) }
                if live {
                    HStack(spacing: 4) {
                        Circle().fill(Color(red: 0.19, green: 0.82, blue: 0.35)).frame(width: 5, height: 5)
                        Text("Live")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.system(size: 11)).foregroundStyle(t.logFG.opacity(0.65))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let error, lines.isEmpty {
                            Text(error).foregroundStyle(t.logFG.opacity(0.7))
                        } else if lines.isEmpty, !loading {
                            Text("No log lines yet").foregroundStyle(t.logFG.opacity(0.6))
                        }
                        ForEach(lines) { l in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                if !l.time.isEmpty { Text(l.time).foregroundStyle(t.logFG.opacity(0.55)) }
                                // Long lines wrap with a hanging indent under the message, never cut.
                                Text(l.message)
                                    .foregroundStyle(l.level == 3 ? Color(red: 1, green: 0.54, blue: 0.5)
                                                     : l.level == 2 ? Color(red: 1, green: 0.7, blue: 0.25)
                                                     : l.level == 1 ? Color(red: 0.39, green: 0.82, blue: 1) : t.logFG)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 1.5)
                            .id(l.id)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: lines.count) { if let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                .onAppear { if let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(t.logBG, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(t.ring, lineWidth: 0.5))
        .environment(\.colorScheme, .dark)
    }
}

/// Loads logs for one target, and keeps them fresh while visible.
@MainActor
final class LogLoader: ObservableObject {
    @Published var lines: [LogLine] = []
    @Published var loading = false
    @Published var error: String?
    @Published var source = ""
    private var task: Task<Void, Never>?

    func start(_ entry: Entry, machineID: String, store: Store) {
        task?.cancel()
        lines = []
        error = nil
        guard let target = entry.target else { return }
        if store.isDemo {
            lines = Demo.logs
            source = Self.title(target)
            return
        }
        source = Self.title(target)
        var vmDir: String?
        if case .vm(let v) = entry.payload { vmDir = v.dir }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.load(target, vmDir: vmDir, machineID: machineID, store: store)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func stop() { task?.cancel() }

    static func title(_ target: Target) -> String {
        switch target {
        case .container(let n): return "Logs · docker logs \(n)"
        case .service(_, let u): return "Logs · journalctl -u \(u.replacingOccurrences(of: ".service", with: ""))"
        case .vm: return "Logs · Lima host agent"
        case .job: return "Logs · the job's standard output"
        }
    }

    private func load(_ target: Target, vmDir: String?, machineID: String, store: Store) async {
        loading = true
        defer { loading = false }
        switch target {
        case .container:
            let r = await store.read(Reads.logs(target), on: machineID)
            lines = MacParser.timestampedLogs(r.stdout + (r.stdout.isEmpty ? r.stderr : ""))
            if r.status != 0, lines.isEmpty { error = r.stderr.isEmpty ? "No logs" : r.stderr }
        case .service:
            let r = await store.read(Reads.logs(target), on: machineID, timeout: 25)
            lines = LimaParser.journal(r.stdout)
            if lines.isEmpty { error = r.stdout.isEmpty ? (r.stderr.isEmpty ? "No journal lines" : r.stderr) : r.stdout }
        case .vm:
            let r = await store.read(Reads.logs(target, vmDir: vmDir, lines: 120), on: machineID)
            lines = Self.limaHostAgent(r.stdout)
            if lines.isEmpty { error = r.stderr.isEmpty ? "No host agent log" : r.stderr }
        case .job:
            let p = await store.read(Reads.logs(target), on: machineID)
            let d = MacParser.launchctlPrint(p.stdout)
            guard let path = d.stdoutPath ?? d.stderrPath, path != "/dev/null" else {
                error = "This job doesn't write its output to a file (no StandardOutPath in its plist)."
                lines = []
                return
            }
            source = "Logs · \((path as NSString).abbreviatingWithTildeInPath)"
            let r = await store.read(Reads.tail(path, lines: 200), on: machineID)
            lines = MacParser.plainLogs(r.stdout)
            if lines.isEmpty { error = r.stderr.isEmpty ? "The log file is empty" : r.stderr }
        }
    }

    /// Lima's host agent logs logrus JSON lines; keep the time and the message.
    static func limaHostAgent(_ text: String) -> [LogLine] {
        let out = DateFormatter()
        out.dateFormat = "HH:mm:ss"
        return text.split(whereSeparator: \.isNewline).enumerated().map { i, line in
            if let data = line.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let msg = (o["msg"] as? String) ?? String(line)
                let level = (o["level"] as? String) ?? "info"
                var time = ""
                if let t = o["time"] as? String, let d = ISO8601DateFormatter().date(from: t) { time = out.string(from: d) }
                return LogLine(id: i, time: time, message: msg, level: level == "error" || level == "fatal" ? 3 : (level == "warning" ? 2 : 0))
            }
            return LogLine(id: i, time: "", message: String(line))
        }
    }
}

// MARK: - Live stats

/// Samples one container (docker stats) or one process (ps) every couple of seconds while the Stats tab is open.
@MainActor
final class LiveStats: ObservableObject {
    @Published var cpu: [Double] = []
    @Published var mem: [Double] = []
    @Published var netIn: [Double] = []
    @Published var netOut: [Double] = []
    @Published var diskRead: [Double] = []
    @Published var diskWrite: [Double] = []
    @Published var latest: ContainerStats?
    @Published var rss: Int64?
    private var last: (Date, ContainerStats)?
    private var task: Task<Void, Never>?

    func start(_ entry: Entry, machineID: String, store: Store) {
        task?.cancel()
        cpu = []; mem = []; netIn = []; netOut = []; diskRead = []; diskWrite = []; latest = nil; last = nil; rss = nil
        if store.isDemo { demo(entry, store: store, machineID: machineID); return }
        switch entry.payload {
        case .container(let c) where c.state == "running":
            task = Task { [weak self] in
                while !Task.isCancelled {
                    let r = await store.read(Reads.containerStats(c.name), on: machineID)
                    if let s = DockerParser.stats(r.stdout)[c.name] { self?.add(s) }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            }
        case .job(let j):
            guard let pid = j.pid else { return }
            task = Task { [weak self] in
                while !Task.isCancelled {
                    let r = await store.read(Reads.processStats(pid), on: machineID)
                    let f = r.stdout.split(separator: " ", omittingEmptySubsequences: true)
                    if f.count >= 2, let c = Double(f[0]), let kb = Int64(f[1].trimmingCharacters(in: .whitespacesAndNewlines)) {
                        self?.cpu.append(c); self?.mem.append(Double(kb * 1024)); self?.rss = kb * 1024
                        self?.trim()
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
        default:
            break
        }
    }

    func stop() { task?.cancel() }

    private func add(_ s: ContainerStats) {
        let now = Date()
        cpu.append(s.cpuPercent)
        mem.append(Double(s.memUsed))
        if let (t, prev) = last {
            let dt = max(now.timeIntervalSince(t), 0.5)
            netIn.append(max(0, Double(s.netIn - prev.netIn) / dt))
            netOut.append(max(0, Double(s.netOut - prev.netOut) / dt))
            diskRead.append(max(0, Double(s.blockRead - prev.blockRead) / dt))
            diskWrite.append(max(0, Double(s.blockWrite - prev.blockWrite) / dt))
        }
        last = (now, s)
        latest = s
        trim()
    }

    private func trim() {
        for kp in [\LiveStats.cpu, \.mem, \.netIn, \.netOut, \.diskRead, \.diskWrite] where self[keyPath: kp].count > 40 {
            self[keyPath: kp].removeFirst(self[keyPath: kp].count - 40)
        }
    }

    private func demo(_ entry: Entry, store: Store, machineID: String) {
        func series(_ seed: Double, _ base: Double, _ amp: Double) -> [Double] { Store.demoSeries(seed, base, amp, floor: 0.02) }
        if case .container(let c) = entry.payload, let s = store.snapshots[machineID]?.stats[c.name] {
            latest = s
            cpu = store.cpuHistory["\(machineID)/\(c.name)"] ?? series(1, s.cpuPercent, s.cpuPercent * 0.5)
            mem = series(2, Double(s.memUsed), Double(s.memUsed) * 0.04)
            netIn = series(3, 12_400, 7_000)
            netOut = series(5, 3_100, 2_000)
            diskWrite = series(4, 48_000, 30_000)
            diskRead = series(6, 2_000, 1_500)
        } else if case .job = entry.payload {
            cpu = series(1, 0.8, 0.5); mem = series(2, 48_000_000, 2_000_000); rss = 48_000_000
        }
    }
}

/// Copies text to the pasteboard.
func copyToPasteboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}
