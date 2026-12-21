import AppKit
import BelowdeckCore
import Combine
import SwiftUI

/// SwiftUI's window and settings openers, captured from a view that is always on screen (a zero-size view inside
/// the menu bar button), so AppKit code such as the global shortcut can open the dashboard and Settings.
@MainActor
final class SceneActions {
    static let shared = SceneActions()
    var openWindow: OpenWindowAction?
    var openSettingsAction: (() -> Void)?

    func openDashboard() {
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("dashboard") == true }), w.isVisible {
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(id: "dashboard")
        }
    }

    func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        openSettingsAction?()
    }
}

/// Reads the scene actions from the environment.
struct SceneActionsCapture: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Color.clear
            .modifier(SettingsCapture())
            .onAppear { SceneActions.shared.openWindow = openWindow }
    }
}

private struct SettingsCapture: ViewModifier {
    @Environment(\.openSettings) private var openSettings
    func body(content: Content) -> some View {
        content.onAppear { SceneActions.shared.openSettingsAction = { openSettings() } }
    }
}

/// The menu bar item and the panel that drops from it.
///
/// Belowdeck draws its own panel window instead of using SwiftUI's `MenuBarExtra`: that window kept its largest
/// size after the content got shorter (after an item's detail, or a section closing), so the panel sat in the
/// middle of a bigger frosted frame. Here the window always takes the content's height, anchored under the menu
/// bar, with the system's menu material behind it.
@MainActor
final class StatusPanelController: NSObject, NSWindowDelegate {
    static let shared = StatusPanelController()

    private var item: NSStatusItem?
    private var panel: PanelWindow?
    private var host: SizingHostingView?
    private var watchers: Set<AnyCancellable> = []
    private var clickMonitor: Any?
    private var lastIcon: IconState?
    /// Bumped on each open, so the panel starts fresh on the machine's list.
    private var generation = 0

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.setAccessibilityTitle("Belowdeck")
            // Zero-size SwiftUI view that captures openWindow and openSettings.
            let capture = NSHostingView(rootView: SceneActionsCapture())
            capture.frame = .zero
            button.addSubview(capture)
        }
        updateIcon()
        Store.shared.objectWillChange
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.updateIcon() }
            .store(in: &watchers)
    }

    private func updateIcon() {
        let state = Store.shared.iconState
        guard state != lastIcon, let button = item?.button else { return }
        lastIcon = state
        button.image = MenuBarImage.make(state)
        button.setAccessibilityLabel(MenuBarImage.label(state))
        button.toolTip = MenuBarImage.label(state)
    }

    var isOpen: Bool { panel?.isVisible == true }

    @objc private func toggle(_ sender: Any?) {
        isOpen ? close() : open()
    }

    func open(detail: String? = nil) {
        let panel = self.panel ?? makePanel()
        generation += 1
        host?.rootView = root(detail: detail)
        host?.layoutSubtreeIfNeeded()
        resize(animate: false)
        panel.alphaValue = 1
        // Like a menu bar extra: Belowdeck becomes the active app while its panel is open, so the panel keeps the
        // keyboard (⌘D, ⌘,, Esc, Tab) until you click elsewhere.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        item?.button?.highlight(true)
        Store.shared.panelOpen = true
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        panel.orderOut(nil)
        item?.button?.highlight(false)
        Store.shared.panelOpen = false
    }

    private func root(detail: String?) -> AnyView {
        AnyView(
            PanelView(initialDetail: detail, close: { [weak self] in self?.close() })
                .id(generation)
                .background(PanelBackdrop())
                .environmentObject(Store.shared)
                .environmentObject(Navigation.shared)
                .fixedSize(horizontal: true, vertical: true)
        )
    }

    private func makePanel() -> PanelWindow {
        let p = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 400),
                            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.delegate = self
        p.onCancel = { [weak self] in self?.close() }

        let host = SizingHostingView(rootView: root(detail: nil))
        host.sizingOptions = [.intrinsicContentSize]
        host.onSizeChange = { [weak self] in self?.resize(animate: false) }
        self.host = host

        // The system's menu material: the same frosted surface as a menu, so text never sits on a see-through
        // background, and it follows Reduce Transparency by itself.
        let effect = NSVisualEffectView()
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = PanelMetrics.radius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.maskImage = Self.mask(radius: PanelMetrics.radius)

        let rim = RimView()
        host.translatesAutoresizingMaskIntoConstraints = false
        rim.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        effect.addSubview(rim)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            rim.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            rim.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            rim.topAnchor.constraint(equalTo: effect.topAnchor),
            rim.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        p.contentView = effect
        self.panel = p
        return p
    }

    /// A stretchable rounded mask, so the material and the shadow follow the corners.
    private static func mask(radius: CGFloat) -> NSImage {
        let d = radius * 2 + 1
        let img = NSImage(size: NSSize(width: d, height: d), flipped: false) { r in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        img.resizingMode = .stretch
        return img
    }

    /// Sizes the window to its content, keeping the top edge under the menu bar item.
    private func resize(animate: Bool) {
        guard let panel, let host else { return }
        let size = host.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        let screen = item?.button?.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        var anchor = NSPoint(x: visible.maxX - size.width - 8, y: visible.maxY)
        if let button = item?.button, let bw = button.window {
            let b = bw.convertToScreen(button.convert(button.bounds, to: nil))
            anchor = NSPoint(x: b.midX - size.width / 2, y: b.minY - 5)
        }
        let height = min(size.height, visible.height - 12)
        var x = anchor.x
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let frame = NSRect(x: x, y: anchor.y - height, width: size.width, height: height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true, animate: animate)
        panel.invalidateShadow()
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Like a menu: going to another window (the dashboard, Settings, another app) closes the panel.
        close()
    }

    // MARK: Snapshots

    /// Saves the open panel window and the screen around it, so a stray frame would show.
    func snapshot(to dir: String) {
        guard let panel else { return }
        Task { @MainActor in
            let url = URL(fileURLWithPath: dir).appendingPathComponent("menu-panel.png")
            _ = await AppDelegate.capture(panel, to: url)
            let screenH = NSScreen.screens.first?.frame.height ?? 0
            let f = panel.frame
            let rect = "\(Int(f.minX)) \(Int(screenH - f.maxY)) \(Int(f.width)) \(Int(f.height))"
            try? rect.write(toFile: dir + "/panel-frame.txt", atomically: true, encoding: .utf8)
        }
    }
}

enum PanelMetrics {
    static let width: CGFloat = 380
    /// The window's corner radius. Cards inside sit `inset` from the edge with `radius - inset` corners.
    static let radius: CGFloat = 20
    static let inset: CGFloat = 8
    static var cardRadius: CGFloat { radius - inset }
}

/// The panel window: borderless, takes key so keyboard shortcuts and Esc work, without activating the app.
final class PanelWindow: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Tells the controller when SwiftUI's content changes size.
final class SizingHostingView: NSHostingView<AnyView> {
    var onSizeChange: (() -> Void)?
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in self?.onSizeChange?() }
    }
}

/// A hairline rim around the panel, brighter at the top, so its edge reads on any wallpaper.
private final class RimView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: PanelMetrics.radius - 0.5, yRadius: PanelMetrics.radius - 0.5)
        path.lineWidth = 1
        (dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.10)).setStroke()
        path.stroke()
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// A tint over the frosted material. The material alone lets bright windows behind show through the text; this
/// keeps a hint of the blur and makes the surface read as solid.
struct PanelBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        (scheme == .dark ? Color(white: 0.11, opacity: 0.80) : Color(white: 0.975, opacity: 0.78))
            .ignoresSafeArea()
    }
}
