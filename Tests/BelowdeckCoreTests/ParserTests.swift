import Foundation
import Testing
@testable import BelowdeckCore

/// Sample output in the shape each tool prints it, with made-up names and documentation addresses.
func fixture(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8)
}

@Suite struct DockerTests {
    @Test func containers() throws {
        let cs = DockerParser.containers(try fixture("docker-ps.jsonl"))
        #expect(cs.count == 13)
        let backend = try #require(cs.first { $0.name == "shop-backend-test" })
        #expect(backend.state == "exited")
        #expect(backend.project == "shop-test")
        #expect(backend.service == "backend")
        #expect(backend.exitCode == 0)
        // Docker keeps reporting the last health of a stopped container; a clean exit isn't a problem.
        #expect(backend.health == "unhealthy")
        #expect(backend.status == .idle)

        let gateway = try #require(cs.first { $0.name == "edge-gateway" })
        #expect(gateway.status == .ok)
        #expect(gateway.health == "healthy")
        #expect(gateway.ports == [PortMapping(hostIP: "127.0.0.1", hostPort: 8000, containerPort: 8000),
                                  PortMapping(hostIP: "127.0.0.1", hostPort: 8001, containerPort: 8001)])
        #expect(gateway.publishedPorts == [8000, 8001])

        let proxy = try #require(cs.first { $0.name == "store-proxy" })
        #expect(proxy.ports == [PortMapping(containerPort: 3128)])
        #expect(proxy.publishedPorts.isEmpty)

        let killed = try #require(cs.first { $0.statusText.hasPrefix("Exited (137)") })
        #expect(killed.exitCode == 137)
        #expect(killed.status == .idle)
    }

    @Test func portFormats() {
        #expect(DockerParser.ports("0.0.0.0:8080->80/tcp, [::]:8080->80/tcp") == [PortMapping(hostIP: "0.0.0.0", hostPort: 8080, containerPort: 80)])
        #expect(DockerParser.ports("0.0.0.0:5000-5001->5000-5001/tcp").first?.hostPort == 5000)
        #expect(DockerParser.ports("53/udp") == [PortMapping(containerPort: 53, proto: "udp")])
        #expect(DockerParser.ports("").isEmpty)
    }

    @Test func statusRules() {
        func c(_ state: String, _ status: String, _ health: String? = nil) -> Container {
            Container(id: "x", name: "x", image: "i", state: state, statusText: status, health: health)
        }
        #expect(c("running", "Up 2 days (unhealthy)", "unhealthy").status == .down)
        #expect(c("running", "Up 3 seconds (health: starting)", "starting").status == .degraded)
        #expect(c("restarting", "Restarting (1) 4 seconds ago").status == .degraded)
        #expect(c("exited", "Exited (1) 2 minutes ago").status == .down)
        #expect(c("exited", "Exited (143) 2 minutes ago").status == .idle)
    }

    @Test func stats() throws {
        let s = DockerParser.stats(try fixture("docker-stats.jsonl"))
        #expect(s.count == 5)
        let a = try #require(s["store-api"])
        #expect(a.cpuPercent == 1.82)
        #expect(a.memUsed == 375 * 1_048_576)
        #expect(a.memLimit == 700 * 1_048_576)
        #expect(a.netIn == 44_000_000)
        #expect(a.netOut == 112_000_000)
        #expect(a.pids == 87)
        let sb = try #require(s["store-worker"])
        #expect(sb.memUsed == 528 * 1024, "\(sb)")
        #expect(s["store-renderer"]?.memLimit == Int64(1.5 * 1_073_741_824))
    }

    @Test func volumesImagesNetworksBuilds() throws {
        let v = DockerParser.volumes(try fixture("docker-volumes.jsonl"))
        #expect(v.count == 7)
        #expect(v.filter(\.anonymous).count == 2)
        #expect(v.contains { $0.project == "store" })

        let i = DockerParser.images(try fixture("docker-images.jsonl"))
        #expect(i.count == 8)
        #expect(i[0].reference == "shop-backend:test")
        #expect(i[0].size == 601_000_000)
        #expect(i[1].size == 5_040_000_000)

        let n = DockerParser.networks(try fixture("docker-networks.jsonl"))
        #expect(n.count == 6)
        #expect(n.first { $0.name == "host" }?.isBuiltIn == true)

        let b = DockerParser.builds(try fixture("docker-builds.jsonl"))
        #expect(b.count == 6)
        #expect(b[0].name == "web")
        #expect(b[0].totalSteps == 15 && b[0].cachedSteps == 9)
        #expect(b[0].itemStatus == .ok)
        let d = try #require(b[0].duration)
        #expect(abs(d - 2.048) < 0.01)
    }

    @Test func bytes() {
        #expect(Bytes.parse("1.31kB") == 1310)
        #expect(Bytes.parse("126B") == 126)
        #expect(Bytes.parse("N/A") == nil)
        #expect(Bytes.format(8 * 1_073_741_824) == "8 GiB")
        #expect(Bytes.format(184 * 1_048_576) == "184 MiB")
        #expect(Bytes.format(3_435_973_837) == "3.2 GiB")
    }
}

@Suite struct LimaTests {
    @Test func instances() throws {
        let vms = LimaParser.instances(try fixture("lima-list.json"))
        #expect(vms.count == 1)
        let vm = vms[0]
        #expect(vm.name == "agent")
        #expect(vm.isRunning && vm.status == .ok)
        #expect(vm.vmType == "vz")
        #expect(vm.cpus == 4)
        #expect(vm.memory == 8 * 1_073_741_824)
        #expect(vm.disk == 60 * 1_073_741_824)
        #expect(vm.osName == "Ubuntu 24.04, arm64")
        #expect(vm.plain)
        #expect(vm.mounts.isEmpty && vm.portForwards.isEmpty)
        #expect(vm.hostLoopback == false)
        #expect(!vm.supportsSnapshots)
    }

    @Test func services() throws {
        let s = LimaParser.services(try fixture("systemctl-show.txt"), vm: "agent")
        #expect(s.count == 2)
        let gw = s[0]
        #expect(gw.unit == "worker-gateway.service")
        #expect(gw.description == "Worker gateway (Agent)")
        #expect(gw.status == .ok)
        #expect(gw.mainPID == 15182)
        #expect(gw.memory == 709_124_096)
        #expect(gw.restarts == 0)
        #expect(LimaParser.isStock(s[1].unit))
        #expect(!LimaParser.isStock(gw.unit))
        #expect(LimaParser.isStock("getty@tty1.service"))
    }

    @Test func usage() throws {
        let u = try #require(LimaParser.usage(try fixture("vm-usage.txt")))
        #expect(u.load1 == 0.01)
        #expect(u.memTotal == 8_308_154_368)
        #expect(u.memUsed == 1_082_777_600)
        #expect(u.diskTotal == 61_285_326_848)
        #expect(u.diskUsed == 13_265_666_048)
    }

    @Test func journal() throws {
        let lines = LimaParser.journal(try fixture("journal.jsonl"))
        #expect(lines.count == 6)
        #expect(lines[1].message.hasPrefix("Accepted publickey for dev"))
        #expect(lines.allSatisfy { $0.time.count == 8 })
    }

    @Test func cachedImages() throws {
        let i = LimaParser.cachedImages(try fixture("lima-images.tsv") + "https://github.com/containerd/nerdctl/releases/download/v2.4.3/nerdctl-full-2.4.3-linux-arm64.tar.gz\t1\t\n")
        #expect(i.count == 1)
        #expect(i[0].name == "Ubuntu 24.04, arm64")
        #expect(i[0].size == 604_539_392)
    }
}

@Suite struct MacTests {
    @Test func launchctl() throws {
        let jobs = MacParser.launchctlList(try fixture("launchctl-list.txt"))
        #expect(jobs.count == 37)
        let failed = try #require(jobs.first { $0.label == "com.example.notes-collect" })
        #expect(failed.pid == nil && failed.lastExit == 1 && failed.status == .down)
        let running = try #require(jobs.first { $0.label == "com.ollama.ollama" })
        #expect(running.pid == 25961 && running.status == .ok)

        let disabled = MacParser.disabled(try fixture("print-disabled.txt"))
        #expect(disabled["com.example.notes-tidy"] == false)
        #expect(disabled["com.apple.ScriptMenuApp"] == true)
    }

    @Test func labelFilter() {
        let all = Config.Launchd()
        #expect(all.shows("com.example.backup"))
        #expect(!all.shows("com.apple.Finder"))
        #expect(!all.shows("application.com.example.app.123.456"))
        let some = Config.Launchd(labels: ["com.example.*", "org.*.boot-*"], hide: ["*-tidy"])
        #expect(some.shows("com.example.backup"))
        #expect(some.shows("org.example.boot-watchdog"))
        #expect(!some.shows("com.example.notes-tidy"))
        #expect(!some.shows("com.ollama.ollama"))
    }

    @Test func lsof() throws {
        let ports = MacParser.listening(try fixture("lsof-listen.txt"))
        // rapportd and AirPlay listen on IPv4 and IPv6; each port is one row.
        #expect(ports.filter { $0.port == 7000 }.count == 1)
        let pg = try #require(ports.first { $0.port == 5433 })
        #expect(pg.command == "postgres")
        // Loopback plus a Tailscale address: shown once.
        #expect(ports.filter { $0.port == 5433 }.count == 1)
        let editor = try #require(ports.first { $0.port == 51807 })
        #expect(editor.command == "Editor A")
        #expect(editor.isLocalOnly)
        #expect(ports == ports.sorted { $0.port < $1.port })
    }

    @Test func launchctlPrint() {
        let text = """
        gui/501/com.example.backup = {
        \tactive count = 0
        \tpath = /Users/dev/Library/LaunchAgents/com.example.backup.plist
        \ttype = LaunchAgent
        \tstate = not running
        \tprogram = /bin/sh
        \tstdout path = /Users/dev/Library/Logs/backup.log
        \tstderr path = /Users/dev/Library/Logs/backup.err
        \truns = 14
        \trun interval = 1800 seconds
        \tenvironment = {
        \t\tPATH => /usr/bin
        \t}
        }
        """
        let d = MacParser.launchctlPrint(text)
        #expect(d.stdoutPath == "/Users/dev/Library/Logs/backup.log")
        #expect(d.runs == 14)
        #expect(d.interval == "1800 seconds")
        #expect(d.state == "not running")
    }
}

@Suite struct ScriptTests {
    @Test func splitsSections() {
        let out = """
        noise
        @@bd:begin docker.ps
        {"Names":"a"}
        @@bd:end docker.ps 0
        @@bd:begin lima.inside agent
        Id=x.service
        @@bd:usage
        0.1 0 0 1/1 1
        @@bd:end lima.inside 0 agent
        @@bd:begin lima.list
        @@bd:end lima.list 127
        """
        let s = Script.sections(out)
        #expect(s.map(\.name) == ["docker.ps", "lima.inside", "lima.list"])
        #expect(s[0].output == "{\"Names\":\"a\"}")
        #expect(s[1].argument == "agent")
        #expect(s[1].status == 0)
        #expect(s[2].status == 127)
    }

    @Test func scriptOnlyReads() {
        let script = Script.poll(.init(units: ["agent": ["a.service"]]))
        for verb in [" start", " stop", " restart", " rm ", " kill", "kickstart", "prune", "delete"] {
            #expect(!script.contains(verb), "poll script must not contain \(verb)")
        }
        #expect(script.contains("limactl list --json"))
        #expect(script.contains("docker ps -a"))
        #expect(script.contains("lsof -nP -iTCP -sTCP:LISTEN"))
    }

    @Test func collectsDockerDown() {
        let sections = [Script.Section(name: "docker.ps", argument: nil,
                                       output: "failed to connect to the docker API at unix:///x.sock; check if the path is correct", status: 1)]
        let s = Collector.snapshot(from: sections, options: .init(sources: [.docker]), config: Config(), previous: nil)
        #expect(s.docker.kind == .notRunning)
        #expect(s.docker.message == "Docker isn't running")
    }

    @Test func hidesStockUnitsUnlessConfigured() throws {
        let inside = try fixture("systemctl-show.txt") + "\n@@bd:usage\n" + (try fixture("vm-usage.txt"))
        let sections = [
            Script.Section(name: "lima.list", argument: nil, output: try fixture("lima-list.json"), status: 0),
            Script.Section(name: "lima.inside", argument: "agent", output: inside, status: 0),
        ]
        let auto = Collector.snapshot(from: sections, options: .init(sources: [.lima]), config: Config(), previous: nil)
        #expect(auto.services.map(\.unit) == ["worker-gateway.service"])
        #expect(auto.usage["agent"]?.memTotal == 8_308_154_368)
        var cfg = Config()
        cfg.lima.units = ["agent": ["worker-gateway.service", "ssh.service"]]
        let named = Collector.snapshot(from: sections, options: .init(sources: [.lima]), config: cfg, previous: nil)
        #expect(named.services.count == 2)
    }
}

@Suite struct PolicyTests {
    let snap = MachineSnapshot(containers: [Container(id: "1", name: "web", image: "x", state: "running", statusText: "Up")],
                               jobs: [Job(label: "com.example.backup", pid: nil, lastExit: 0)])

    @Test func readOnlyByDefault() {
        let m = Config.Machine(id: "a", name: "A", connection: .local)
        #expect(ActionPolicy.request(.restart, .container("web"), machine: m, snapshot: snap) == .failure(.actionsOff))
    }

    @Test func productionIsViewOnly() {
        let m = Config.Machine(id: "a", name: "A", connection: .ssh("prod"), role: .production, allowActions: true)
        #expect(ActionPolicy.request(.restart, .container("web"), machine: m, snapshot: snap) == .failure(.production))
    }

    @Test func onlyNamesThatWereSeen() {
        let m = Config.Machine(id: "a", name: "A", connection: .local, allowActions: true)
        #expect(ActionPolicy.request(.stop, .container("web; rm -rf ~"), machine: m, snapshot: snap) == .failure(.notSeen))
        guard case .success(let r) = ActionPolicy.request(.restart, .container("web"), machine: m, snapshot: snap) else {
            Issue.record("expected a request"); return
        }
        #expect(r.command == "docker restart web")
        #expect(r.title == "Restart web?")
    }

    @Test func quoting() {
        #expect(shellQuote("web") == "web")
        #expect(shellQuote("it's") == "'it'\\''s'")
        #expect(shellQuote("a b") == "'a b'")
        #expect(ActionPolicy.command(.restart, .job("com.example.backup")) == "launchctl kickstart -k gui/$(id -u)/com.example.backup")
        #expect(ActionPolicy.command(.restart, .service(vm: "agent", unit: "x.service"))
                == "limactl shell --workdir / agent -- sudo -n systemctl restart x.service")
    }
}

@Suite struct ConfigTests {
    @Test func example() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("config.example.json")
        let cfg = try Config.load(from: url)
        #expect(cfg.machines.count == 3)
        #expect(cfg.machines[0].connection == .local)
        #expect(cfg.machines[1].connection == .ssh("prod-mini"))
        #expect(cfg.machines[1].role == .production)
        #expect(!cfg.machines[1].actionsAllowed)
        #expect(cfg.checks.first?.expect == 200)
    }

    @Test func defaults() throws {
        let cfg = try Config.decode(Data("{}".utf8))
        #expect(cfg.machines.count == 1)
        #expect(cfg.machines[0].connection == .local)
        #expect(!cfg.machines[0].allowActions)
        #expect(cfg.poll.open == 5)
    }

    @Test func roundTrip() throws {
        let data = try JSONEncoder().encode(Demo.config)
        #expect(try Config.decode(data) == Demo.config)
    }
}

/// A production VM that reports about itself over a locked SSH key: the key ignores the script Belowdeck sends and
/// prints this report instead. The fixture is a sample report with made-up names.
@Suite struct SelfReportingVMTests {
    func snapshot(_ text: String) -> MachineSnapshot {
        Collector.snapshot(from: Script.sections(text), options: Script.Options(sources: [.lima, .docker]),
                           config: Config(), previous: nil)
    }

    @Test func report() throws {
        let s = snapshot(try fixture("vm-report.txt"))
        #expect(s.vms.map(\.name) == ["prod"])
        #expect(s.vms.first?.isRunning == true)
        #expect(s.containers.count == 3)
        #expect(s.usage["prod"]?.memTotal ?? 0 > 0)
        #expect(s.usage["prod"]?.diskTotal ?? 0 > 0)
        #expect(s.services.first { $0.unit == "last-backup" }?.stateText.hasSuffix("min ago") == true)
        #expect(s.services.first { $0.unit == "last-offsite-upload" }?.status == .idle)
        #expect(s.services.first { $0.unit == "backup.timer" }?.status == .ok)
        #expect(s.jobs.isEmpty && s.listening.isEmpty)
        #expect(s.problems.isEmpty)
    }

    @Test func staleBackupIsAProblem() {
        let s = snapshot("""
        @@bd:begin lima.list
        {"name":"prod","status":"Running"}
        @@bd:end lima.list 0
        @@bd:begin lima.inside prod
        Id=last-backup
        LoadState=loaded
        ActiveState=failed
        SubState=stale
        Note=3 h ago
        @@bd:end lima.inside 0 prod
        """)
        #expect(s.problems == ["prod/last-backup"])
        #expect(s.services.first?.stateText == "failed (stale) · 3 h ago")
    }
}
