import Testing
@testable import BelowdeckCore

@Suite struct DisplayTests {
    @Test func homePath() {
        #expect(Display.homePath("/Users/dev/.lima/agent") == "~/.lima/agent")
        #expect(Display.homePath("/home/ubuntu/app/logs") == "~/app/logs")
        #expect(Display.homePath("/root/.config") == "~/.config")
        #expect(Display.homePath("/Users/someone") == "~")
        #expect(Display.homePath("/Users/Shared/lima") == "/Users/Shared/lima")
        #expect(Display.homePath("/var/lib/docker/volumes/x") == "/var/lib/docker/volumes/x")
        #expect(Display.homePath("~/.lima/agent") == "~/.lima/agent")
    }

    @Test func graphTop() {
        // Far below the limit: scale to the data, with headroom.
        #expect(Display.graphTop([10, 20], ceiling: 512) == 25)
        // Near the limit: the limit is the top.
        #expect(Display.graphTop([10, 300], ceiling: 512) == 512)
        #expect(Display.graphTop([2, 4], ceiling: nil) == 5)
        #expect(Display.graphTop([], ceiling: nil) > 0)
    }

    @Test func machineSymbol() {
        #expect(Display.machineSymbol(name: "Laptop", note: "This Mac · MacBook Pro", isLocal: true, isProduction: false) == "laptopcomputer")
        #expect(Display.machineSymbol(name: "Build box", note: "M4 Pro mini · development", isLocal: false, isProduction: false) == "macmini")
        #expect(Display.machineSymbol(name: "Studio", note: "M4 Pro · development", isLocal: true, isProduction: false) == "macstudio")
        #expect(Display.machineSymbol(name: "Prod mini", note: "M4 · production", isLocal: false, isProduction: true) == "macmini")
        #expect(Display.machineSymbol(name: "Core", note: nil, isLocal: false, isProduction: true) == "server.rack")
    }

    @Test func vmLine() {
        let vm = VM(name: "agent", state: "Running", vmType: "vz", arch: "aarch64", cpus: 4, memory: 8 * 1_073_741_824,
                    disk: 0, dir: "/Users/x/.lima/agent")
        let gw = VMService(vm: "agent", unit: "app-gateway.service", activeState: "active", subState: "running")
        let ssh = VMService(vm: "agent", unit: "ssh.service", activeState: "active", subState: "running")
        #expect(Display.vmLine(vm, services: [ssh, gw]) == "app-gateway active")
        #expect(Display.vmLine(vm, services: [ssh]) == "4 CPU · 8 GiB")
        var colima = vm
        colima.managedBy = "Colima"
        #expect(Display.vmLine(colima, services: []) == "Colima's Docker VM")
        var stopped = vm
        stopped.state = "Stopped"
        #expect(Display.vmLine(stopped, services: [gw]) == "Stopped")
    }
}
