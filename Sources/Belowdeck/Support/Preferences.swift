import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// App preferences that are about this Mac's copy of Belowdeck rather than what it watches, so they live in the
/// app's defaults and not in config.json.
@MainActor
enum Preferences {
    private static let d = UserDefaults.standard

    static var showInDock: Bool {
        get { d.bool(forKey: "showInDock") }
        set { d.set(newValue, forKey: "showInDock"); applyDockIcon() }
    }

    static func applyDockIcon() {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    static var dashboardShortcut: DashboardShortcut {
        get { DashboardShortcut(rawValue: d.string(forKey: "dashboardShortcut") ?? "") ?? .none }
        set { d.set(newValue.rawValue, forKey: "dashboardShortcut"); HotKey.shared.apply(newValue) }
    }

    static var settingsPane: SettingsPane {
        get { SettingsPane(rawValue: d.string(forKey: "settingsPane") ?? "") ?? .general }
        set { d.set(newValue.rawValue, forKey: "settingsPane") }
    }
}

/// A few fixed choices for the global dashboard shortcut, so there is no recorder to get wrong.
enum DashboardShortcut: String, CaseIterable, Identifiable {
    case none = "none", optCmdB = "opt-cmd-b", ctrlOptB = "ctrl-opt-b", ctrlOptCmdD = "ctrl-opt-cmd-d"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .optCmdB: return "⌥⌘B"
        case .ctrlOptB: return "⌃⌥B"
        case .ctrlOptCmdD: return "⌃⌥⌘D"
        }
    }

    fileprivate var key: (code: UInt32, mods: UInt32)? {
        switch self {
        case .none: return nil
        case .optCmdB: return (UInt32(kVK_ANSI_B), UInt32(optionKey | cmdKey))
        case .ctrlOptB: return (UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey))
        case .ctrlOptCmdD: return (UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey | cmdKey))
        }
    }
}

/// A system-wide shortcut that opens the dashboard. Carbon's hot keys need no Accessibility permission.
@MainActor
final class HotKey {
    static let shared = HotKey()
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var failed = false

    func apply(_ s: DashboardShortcut) {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        failed = false
        guard let key = s.key else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { SceneActions.shared.openDashboard() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x4244_4B44), id: 1)  // "BDKD"
        let status = RegisterEventHotKey(key.code, key.mods, id, GetApplicationEventTarget(), 0, &ref)
        failed = status != noErr
    }
}

/// Open at login, through the system's own login items. The switch shows what the system says, not what we hope.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var status: SMAppService.Status = SMAppService.mainApp.status
    @Published var error: String?

    func refresh() { status = SMAppService.mainApp.status }

    var isOn: Bool { status == .enabled || status == .requiresApproval }

    func set(_ on: Bool) {
        error = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
