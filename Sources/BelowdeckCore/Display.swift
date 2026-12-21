import Foundation

/// Small display rules shared by the panel and the dashboard. Pure, so they are tested.
public enum Display {
    /// Shortens a home folder to `~`, on this Mac or on a remote one: `/Users/you/.lima/dev` → `~/.lima/dev`.
    /// Lima and Colima keep their files in the home folder of the user who runs them, which is the user Belowdeck
    /// connects as, so `~` names the same place on that machine. Other paths come back unchanged.
    public static func homePath(_ path: String) -> String {
        for root in ["/Users/", "/home/"] where path.hasPrefix(root) {
            let rest = path.dropFirst(root.count)
            guard let slash = rest.firstIndex(of: "/") else { return path == root ? path : "~" }
            let user = rest[rest.startIndex..<slash]
            if user.isEmpty || user == "Shared" { return path }
            return "~" + rest[slash...]
        }
        if path == "/root" { return "~" }
        if path.hasPrefix("/root/") { return "~" + path.dropFirst("/root".count) }
        return path
    }

    /// The top of a graph's scale. A fixed ceiling (a memory limit, a disk size) is used once the data reaches a
    /// quarter of it; below that the line would lie flat on the floor, so the graph scales to the data instead and
    /// the card's small print still names the limit.
    public static func graphTop(_ values: [Double], ceiling: Double?) -> Double {
        let peak = values.max() ?? 0
        if let ceiling, ceiling > 0, peak >= ceiling * 0.25 { return ceiling }
        return max(peak * 1.25, 0.0001)
    }

    /// The SF Symbol for a machine, from what the config says it is.
    public static func machineSymbol(name: String, note: String?, isLocal: Bool, isProduction: Bool) -> String {
        let text = (name + " " + (note ?? "")).lowercased()
        if text.contains("macbook") || text.contains("laptop") { return "laptopcomputer" }
        if text.contains("studio") && !text.contains("mini") { return "macstudio" }
        if text.contains("imac") { return "desktopcomputer" }
        if text.contains("mini") { return "macmini" }
        if isProduction { return "server.rack" }
        return isLocal ? "desktopcomputer" : "server.rack"
    }

    /// One short line for a VM in the menu bar panel, where the dot already says running and the right column
    /// already shows load and memory: "app-server active", "Colima's Docker VM", "4 CPU · 8 GiB".
    public static func vmLine(_ v: VM, services: [VMService]) -> String {
        guard v.isRunning else { return v.state }
        if let owner = v.managedBy { return "\(owner)'s Docker VM" }
        if let main = services.first(where: { $0.vm == v.name && !LimaParser.isStock($0.unit) }) {
            return "\(main.unit.replacingOccurrences(of: ".service", with: "")) \(main.activeState)"
        }
        return "\(v.cpus) CPU · \(Bytes.format(v.memory))"
    }
}
