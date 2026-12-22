import AppKit
import BelowdeckCore
import ScreenCaptureKit
import SwiftUI

/// Command-line flags, for development and screenshots:
///
///     --help                       print the flags and quit; an unknown flag quits too (LaunchArguments)
///     --demo                       placeholder machines, no polling
///     --preview-panel              the menu bar panel in a normal window
///     --open-panel                 open the real menu bar panel at launch
///     --preview-dashboard          open the dashboard at launch
///     --preview-settings <pane>    open Settings at launch on a pane: general, machines, checks, actions, about
///     --config <path>              read and write another config file
///     --machine <id> --page <page> --select <entry id> --tab <Info|Stats|Logs>
///     --panel-detail <entry id>    open the panel on an item
///     --appearance dark|light
///     --snapshot <dir>             save PNGs of the preview windows after they settle
///     --poll-once                  print what one poll of each machine found, then quit
enum Args {
    static let all = CommandLine.arguments
    static func value(_ flag: String) -> String? {
        guard let i = all.firstIndex(of: flag), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
    static func has(_ flag: String) -> Bool { all.contains(flag) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var previewWindows: [NSWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let a = Args.value("--appearance") { NSApp.appearance = NSAppearance(named: a == "light" ? .aqua : .darkAqua) }
        if Args.has("--poll-once") { Task { await pollOnce() }; return }
        Preferences.applyDockIcon()
        Store.shared.start()
        StatusPanelController.shared.install()
        HotKey.shared.apply(Preferences.dashboardShortcut)

        let nav = Navigation.shared
        if let m = Args.value("--machine") { nav.machineID = m }
        if let p = Args.value("--page"), let page = Page(rawValue: p) { nav.page = page }
        if let s = Args.value("--select") { nav.selected = s }
        if let tab = Args.value("--tab"), let tb = DetailTab(rawValue: tab) { nav.tab = tb }

        if Args.has("--preview-panel") {
            show(PanelView(initialDetail: Args.value("--panel-detail")), title: "Belowdeck panel", size: NSSize(width: 380, height: 820), panel: true)
        }
        if Args.has("--preview-dashboard") {
            // Window restoration can override the scene's launch behaviour, so open it explicitly too.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SceneActions.shared.openDashboard() }
        }
        if Args.has("--open-panel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                StatusPanelController.shared.open(detail: Args.value("--panel-detail"))
                if let dir = Args.value("--snapshot") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { StatusPanelController.shared.snapshot(to: dir) }
                }
            }
        }
        if let pane = Args.value("--preview-settings") {
            if let p = SettingsPane(rawValue: pane) { SettingsModel.shared.pane = p }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                SceneActions.shared.openSettings()
                if let dir = Args.value("--snapshot") { Self.snapshotWindow(prefix: "com_apple_SwiftUI_Settings", name: "settings-\(pane).png", to: dir) }
            }
        }
    }

    /// A menu bar app keeps running with no windows open.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Clicking the Dock icon (when it is shown) opens the dashboard.
        if !flag { SceneActions.shared.openDashboard() }
        return true
    }

    /// Saves a window whose identifier starts with `prefix` once it has settled.
    static func snapshotWindow(prefix: String, name: String, to dir: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            Task { @MainActor in
                guard let w = NSApp.windows.first(where: { ($0.identifier?.rawValue.hasPrefix(prefix) == true) && $0.isVisible }) else {
                    FileHandle.standardError.write("no window \(prefix): \(NSApp.windows.map { $0.identifier?.rawValue ?? "-" })\n".data(using: .utf8)!)
                    return
                }
                w.makeKeyAndOrderFront(nil)
                try? await Task.sleep(nanoseconds: 500_000_000)
                _ = await capture(w, to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }

    private func show<V: View>(_ view: V, title: String, size: NSSize, panel: Bool) {
        // The panel preview is borderless, like the real menu bar panel, so no title bar strip shows above it.
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: panel ? [.borderless, .fullSizeContentView] : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isOpaque = false
        w.backgroundColor = .clear
        if panel {
            w.standardWindowButton(.closeButton)?.isHidden = true
            w.standardWindowButton(.miniaturizeButton)?.isHidden = true
            w.standardWindowButton(.zoomButton)?.isHidden = true
        }
        let root = view
            .environmentObject(Store.shared)
            .environmentObject(Navigation.shared)
        let host = NSHostingView(rootView: AnyView(panel
            ? AnyView(root.background(PanelBackdrop()).background(VisualEffect(material: .menu)).clipShape(RoundedRectangle(cornerRadius: PanelMetrics.radius, style: .continuous)))
            : AnyView(root)))
        w.contentView = host
        w.setContentSize(size)
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        previewWindows.append(w)

        if let dir = Args.value("--snapshot") {
            let file = URL(fileURLWithPath: dir).appendingPathComponent(title.lowercased().replacingOccurrences(of: " ", with: "-") + ".png")
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                Task { @MainActor in
                    if await Self.capture(w, to: file) { return }
                    guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: file)
                }
            }
        }
    }

    /// Saves the dashboard scene's window once it has settled.
    static func snapshotDashboard(to dir: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            Task { @MainActor in
                guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("dashboard") == true && $0.isVisible }) else { return }
                NSApp.activate(ignoringOtherApps: true)
                w.makeKeyAndOrderFront(nil)
                try? await Task.sleep(nanoseconds: 500_000_000)
                _ = await capture(w, to: URL(fileURLWithPath: dir).appendingPathComponent("belowdeck.png"))
            }
        }
    }

    static func capture(_ w: NSWindow, to file: URL) async -> Bool {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let scw = content.windows.first(where: { $0.windowID == CGWindowID(w.windowNumber) }) else { return false }
            let cfg = SCStreamConfiguration()
            cfg.width = Int(w.frame.width * w.backingScaleFactor)
            cfg.height = Int(w.frame.height * w.backingScaleFactor)
            cfg.showsCursor = false
            let img = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: scw), configuration: cfg)
            try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: file)
            return true
        } catch {
            return false
        }
    }

    /// `--poll-once`: a quick check of the collectors from the command line.
    private func pollOnce() async {
        let store = Store.shared
        for m in store.config.machines where m.enabled {
            let opts = Script.Options(sources: Set(m.sources), units: store.config.lima.units)
            let started = Date()
            let r = await store.runner(for: m).run(Script.poll(opts), timeout: 60)
            let s = Collector.snapshot(from: Script.sections(r.stdout), options: opts, config: store.config, previous: nil)
            print("== \(m.name) (\(m.id)) exit \(r.status) in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
            if r.status == 255 { print("   ssh: \(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))"); continue }
            print("   docker: \(s.docker.kind) \(s.docker.message ?? "") context=\(s.dockerContext ?? "-") containers=\(s.containers.count) volumes=\(s.volumes.count) images=\(s.images.count) networks=\(s.networks.count) builds=\(s.builds.count)")
            print("   lima: \(s.lima.kind) vms=\(s.vms.map { "\($0.name):\($0.state)" }) disks=\(s.disks.count) images=\(s.limaImages.map(\.name))")
            print("   services: \(s.services.map { "\($0.vm)/\($0.unit)=\($0.stateText)" })")
            print("   usage: \(s.usage.map { "\($0.key): load \($0.value.load1) mem \(Bytes.format($0.value.memUsed))/\(Bytes.format($0.value.memTotal))" })")
            print("   launchd: \(s.launchd.kind) jobs=\(s.jobs.count) problems=\(s.jobs.filter { $0.status == .down }.map(\.label))")
            print("   ports: \(s.listening.count) listening")
            print("   problems: \(s.problems)")
            let h = s.host
            print("   host: cpu=\(h?.cpu.map { String(format: "%.0f%%", $0) } ?? "-") gpu=\(h?.gpu.map { String(format: "%.0f%%", $0) } ?? "-") mem=\(h?.memUsedPercent.map { "\($0)%" } ?? "-") disk=\(h?.diskUsedPercent.map { "\($0)%" } ?? "-") free=\(h?.diskFree.map { "\($0 / 1_000_000_000) GB" } ?? "-")")
        }
        exit(0)
    }
}

/// Checks the command line before the app, and with it the Store and its polling, exists.
@main
enum Launch {
    @MainActor static func main() {
        switch LaunchArguments.check(Array(CommandLine.arguments.dropFirst())) {
        case .run:
            BelowdeckApp.main()
        case .help:
            print(LaunchArguments.usage)
        case .refused(let why):
            FileHandle.standardError.write(Data("Belowdeck: \(why)\n\(LaunchArguments.usage)\n".utf8))
            exit(64)
        }
    }
}

struct BelowdeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    // Not observed here: observing at the App level would rebuild every scene on each poll.
    private let store = Store.shared
    private let nav = Navigation.shared

    var body: some Scene {
        // The menu bar item and its panel are AppKit (StatusPanelController), so the panel's window always fits
        // its content. The dashboard and Settings are SwiftUI scenes.
        Window("Belowdeck", id: "dashboard") {
            DashboardView()
                .environmentObject(store)
                .environmentObject(nav)
                .task {
                    guard Args.has("--preview-dashboard"), let dir = Args.value("--snapshot") else { return }
                    AppDelegate.snapshotDashboard(to: dir)
                }
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1352, height: 852)
        .openAtLaunch(Args.has("--preview-dashboard"))

        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}

extension Scene {
    /// The dashboard opens from the menu bar, not at launch.
    func openAtLaunch(_ open: Bool) -> some Scene {
        defaultLaunchBehavior(open ? .presented : .suppressed)
    }
}

extension MenuBarImage {
    static func label(_ s: IconState) -> String {
        switch s {
        case .good: return "Belowdeck, all good"
        case .down(let n): return "Belowdeck, \(plural(n, "problem"))"
        case .needsYou: return "Belowdeck, needs you"
        }
    }
}
