import Foundation

/// Placeholder machines for `--demo` and screenshots. No real hosts, names or addresses.
public enum Demo {
    public static let config = Config(
        poll: .init(open: 5, closed: 30),
        machines: [
            .init(id: "studio", name: "Studio", connection: .local, role: .development, allowActions: true, note: "M4 Pro · development"),
            .init(id: "web", name: "Web server", connection: .ssh("web-server"), role: .production, sources: [.lima, .docker],
                  note: "Linux · reports about itself"),
            .init(id: "prod", name: "Prod mini", connection: .ssh("prod-mini"), role: .production, note: "M4 · production"),
            .init(id: "laptop", name: "Laptop", connection: .ssh("laptop"), role: .development, note: "MacBook Pro"),
        ],
        launchd: .init(labels: ["com.example.*"]),
        lima: .init(units: ["devbox": ["app-server.service", "ssh.service"]]),
        checks: [
            .init(name: "Staging ping", url: "https://staging.example.com/health", machine: "studio"),
            .init(name: "API health", url: "http://127.0.0.1:8080/health", machine: "studio"),
        ]
    )

    static func c(_ name: String, _ image: String, _ state: String = "running", status: String = "Up 2 days",
                  health: String? = nil, ports: [PortMapping] = [], project: String? = nil, service: String? = nil) -> Container {
        Container(id: String(name.hashValue, radix: 16).suffix(12).description, name: name, image: image, state: state,
                  statusText: status, health: health, ports: ports, project: project, service: service,
                  createdAt: "2026-12-16 09:12:40 +1100 AEDT", runningFor: "2 days ago", command: "\"docker-entrypoint.sh\"",
                  networks: [project.map { "\($0)_default" } ?? "bridge"], mounts: [], size: "0B (virtual 214MB)")
    }

    static func p(_ host: Int, _ inner: Int? = nil) -> PortMapping {
        PortMapping(hostIP: "127.0.0.1", hostPort: host, containerPort: inner ?? host)
    }

    public static func snapshot(for id: String) -> MachineSnapshot {
        switch id {
        case "studio": return studio
        case "prod": return prod
        case "web": return web
        default: return .unreachable("Asleep · last seen 20:52")
        }
    }

    static var studio: MachineSnapshot {
        let containers = [
            c("shop-web", "example/shop-web:dev", status: "Up 2 days (healthy)", health: "healthy", ports: [p(3010, 3000)], project: "shop", service: "web"),
            c("shop-api", "example/shop-api:dev", status: "Up 4 minutes (unhealthy)", health: "unhealthy", ports: [p(4000)], project: "shop", service: "api"),
            c("shop-db", "postgres:17", status: "Up 2 days (healthy)", health: "healthy", ports: [p(5434, 5432)], project: "shop", service: "db"),
            c("mail-catcher", "axllent/mailpit:latest", status: "Up 2 days (healthy)", health: "healthy", ports: [p(8025), p(2525, 25)]),
            c("search", "getmeili/meilisearch:v1.12", ports: [p(7700)]),
            c("worker", "example/worker:dev"),
            c("admin", "example/admin:dev", status: "Up 2 days (healthy)", health: "healthy", ports: [p(3020)]),
            c("payments", "example/payments:dev", status: "Up 2 days (healthy)", health: "healthy", ports: [p(4010)]),
            c("redis", "redis:7-alpine", ports: [PortMapping(containerPort: 6379)]),
            c("proxy", "caddy:2", ports: [p(8443, 443)]),
            c("fixture", "example/fixture:dev", "exited", status: "Exited (0) 5 hours ago"),
            c("seed-job", "example/seed:dev", "exited", status: "Exited (0) 2 days ago"),
        ]
        var stats: [String: ContainerStats] = [:]
        for (i, ct) in containers.enumerated() where ct.state == "running" {
            stats[ct.name] = ContainerStats(name: ct.name, cpuPercent: [3.2, 41.8, 1.1, 0.4, 2.3, 0.1, 0.8, 2.6, 0.3, 0.1][i % 10],
                                            memUsed: Int64([184, 241, 96, 22, 612, 8, 64, 241, 12, 3][i % 10]) << 20,
                                            memLimit: 512 << 20, netIn: 12_400_000, netOut: 3_100_000,
                                            blockRead: 48_000_000, blockWrite: 2_000_000, pids: 14)
        }
        let gib: Int64 = 1 << 30
        return MachineSnapshot(
            updated: Date(), took: 0.6, docker: .ok, dockerContext: "colima",
            containers: containers, stats: stats,
            volumes: [
                Volume(name: "shop_pg_data", driver: "local", mountpoint: "/var/lib/docker/volumes/shop_pg_data/_data", project: "shop", size: "412MB"),
                Volume(name: "shop_uploads", driver: "local", mountpoint: "/var/lib/docker/volumes/shop_uploads/_data", project: "shop", size: "1.2GB"),
                Volume(name: "search-index", driver: "local", mountpoint: "/var/lib/docker/volumes/search-index/_data", size: "96MB"),
                Volume(name: "worker-state", driver: "local", mountpoint: "/var/lib/docker/volumes/worker-state/_data", size: "38MB"),
                Volume(name: "3f9c0a7e5d1b", driver: "local", mountpoint: "/var/lib/docker/volumes/3f9c0a7e5d1b/_data", anonymous: true),
            ],
            images: [
                DockerImage(id: "47712daa3992", repository: "example/shop-api", tag: "dev", size: 601_000_000, created: "2 hours ago", containers: 1),
                DockerImage(id: "bbe2c97beca1", repository: "example/payments", tag: "dev", size: 1_840_000_000, created: "2 days ago", containers: 1),
                DockerImage(id: "1c2d3e4f5a6b", repository: "postgres", tag: "17", size: 438_000_000, created: "3 weeks ago", containers: 1),
                DockerImage(id: "9a8b7c6d5e4f", repository: "redis", tag: "7-alpine", size: 41_000_000, created: "5 weeks ago", containers: 1),
                DockerImage(id: "0f1e2d3c4b5a", repository: "axllent/mailpit", tag: "latest", size: 32_000_000, created: "2 months ago", containers: 1),
            ],
            networks: [
                DockerNetwork(id: "52895aef81a9", name: "bridge", driver: "bridge", scope: "local"),
                DockerNetwork(id: "0f859a3478d7", name: "host", driver: "host", scope: "local"),
                DockerNetwork(id: "7e6d5c4b3a29", name: "none", driver: "null", scope: "local"),
                DockerNetwork(id: "a1b2c3d4e5f6", name: "shop_default", driver: "bridge", scope: "local"),
            ],
            builds: [
                Build(name: "shop-api", ref: "colima/colima/vz7nu4b8kzrci18yh26tx6nkt", status: "Completed",
                      created: Date().addingTimeInterval(-7200), completed: Date().addingTimeInterval(-7158), totalSteps: 19, cachedSteps: 5),
                Build(name: "shop-web", ref: "colima/colima/84iyyk34vel9dvrgk65yps2n1", status: "Completed",
                      created: Date().addingTimeInterval(-7300), completed: Date().addingTimeInterval(-7270), totalSteps: 15, cachedSteps: 9),
                Build(name: "payments", ref: "colima/colima/837vp5bdsny1bhabo4i5s7xqz", status: "Error",
                      created: Date().addingTimeInterval(-90000), completed: Date().addingTimeInterval(-89900), totalSteps: 22, cachedSteps: 4),
            ],
            lima: .ok,
            vms: [
                VM(name: "devbox", state: "Running", vmType: "vz", arch: "aarch64", cpus: 4, memory: 8 * gib, disk: 60 * gib,
                   dir: "~/.lima/devbox", image: "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-arm64.img",
                   sshPort: 51203, plain: true, hostLoopback: false),
                VM(name: "colima", state: "Running", vmType: "vz", arch: "aarch64", cpus: 4, memory: 8 * gib, disk: 100 * gib,
                   dir: "~/.colima/_lima/colima", image: "https://github.com/abiosoft/colima-core/releases/download/v0.8/ubuntu-24.04-minimal-cloudimg-arm64-docker.qcow2",
                   sshPort: 51210, mounts: ["~"]),
            ],
            limaImages: [
                LimaImage(url: "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-arm64.img",
                          size: 604_539_392, lastModified: "Mon, 14 Dec 2026 16:31:35 GMT"),
            ],
            services: [
                VMService(vm: "devbox", unit: "app-server.service", description: "App server", activeState: "active", subState: "running",
                          mainPID: 1184, memory: 412 << 20, since: "Tue 2026-12-15 17:10:02 AEDT"),
                VMService(vm: "devbox", unit: "ssh.service", description: "OpenBSD Secure Shell server", activeState: "active",
                          subState: "running", mainPID: 702, memory: 6 << 20, since: "Tue 2026-12-15 17:09:58 AEDT"),
            ],
            usage: ["devbox": VMUsage(load1: 0.42, memTotal: 8 * gib, memUsed: 3_435_973_837, diskTotal: 60 * gib, diskUsed: 22_978_002_944)],
            launchd: .ok,
            jobs: [
                Job(label: "com.example.backup", pid: nil, lastExit: 0),
                Job(label: "com.example.boot-watchdog", pid: 512, lastExit: 0),
                Job(label: "com.example.dev-postgres", pid: 1877, lastExit: 0),
                Job(label: "com.example.notes-sync", pid: nil, lastExit: 0),
                Job(label: "com.example.preview-server", pid: 2210, lastExit: 0),
            ],
            ports: .ok,
            listening: [
                ListeningPort(command: "postgres", pid: 1877, user: "dev", address: "127.0.0.1", port: 5432, ipv6: false),
                ListeningPort(command: "node", pid: 2210, user: "dev", address: "127.0.0.1", port: 3000, ipv6: false),
                ListeningPort(command: "limactl", pid: 2351, user: "dev", address: "127.0.0.1", port: 51203, ipv6: false),
                ListeningPort(command: "ollama", pid: 2596, user: "dev", address: "127.0.0.1", port: 11434, ipv6: false),
                ListeningPort(command: "ControlCenter", pid: 640, user: "dev", address: "*", port: 7000, ipv6: true),
            ],
            checks: [
                CheckResult(name: "Staging ping", url: "https://staging.example.com/health", code: 200, latencyMs: 84, expected: 200),
                CheckResult(name: "API health", url: "http://127.0.0.1:8080/health", code: 200, latencyMs: 9, expected: 200),
            ],
            host: HostMetrics(cpu: 34, gpu: 12, memTotal: 68_719_476_736, memFreePercent: 60, diskUsed: 686_000_000_000, diskFree: 281_000_000_000))
    }

    static var prod: MachineSnapshot {
        let gib: Int64 = 1 << 30
        return MachineSnapshot(
            updated: Date(), took: 0.9, docker: .ok, dockerContext: "colima",
            containers: [
                c("shop-web", "example/shop-web:1.4.2", status: "Up 9 days (healthy)", health: "healthy", ports: [p(3010, 3000)], project: "shop", service: "web"),
                c("shop-api", "example/shop-api:1.4.2", status: "Up 9 days (healthy)", health: "healthy", ports: [p(4000)], project: "shop", service: "api"),
                c("shop-db", "postgres:17", status: "Up 9 days (healthy)", health: "healthy", project: "shop", service: "db"),
                c("tunnel", "cloudflare/cloudflared:latest", status: "Up 9 days"),
                c("admin", "example/admin:1.8.0", status: "Up 9 days (healthy)", health: "healthy", ports: [p(3020)]),
                c("payments", "example/payments:1.8.0", status: "Up 9 days (healthy)", health: "healthy", ports: [p(4010)]),
                c("redis", "redis:7-alpine", status: "Up 9 days"),
            ],
            lima: .ok,
            vms: [
                VM(name: "devbox", state: "Running", vmType: "vz", arch: "aarch64", cpus: 4, memory: 8 * gib, disk: 60 * gib,
                   dir: "~/.lima/devbox", image: "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-arm64.img"),
            ],
            services: [VMService(vm: "devbox", unit: "app-server.service", activeState: "active", subState: "running", mainPID: 1022)],
            launchd: .ok,
            jobs: [Job(label: "com.example.backup", pid: nil, lastExit: 0), Job(label: "com.example.boot-watchdog", pid: 488, lastExit: 0)],
            ports: .ok,
            host: HostMetrics(cpu: 9, gpu: 0, memTotal: 17_179_869_184, memFreePercent: 38, diskUsed: 142_000_000_000, diskFree: 352_000_000_000))
    }

    static var web: MachineSnapshot {
        let gib: Int64 = 1 << 30
        return MachineSnapshot(
            updated: Date(), took: 0.4, docker: .ok,
            containers: [
                c("shop-web", "example/shop-web:1.4.2", status: "Up 9 days (healthy)", health: "healthy", project: "shop", service: "web"),
                c("shop-worker", "example/worker:1.4.2", status: "Up 9 days", project: "shop", service: "worker"),
            ],
            lima: .ok,
            vms: [VM(name: "web", state: "Running", vmType: "vz", arch: "aarch64", cpus: 2, memory: 4 * gib, disk: 40 * gib, dir: "")],
            services: [VMService(vm: "web", unit: "webapp.service", activeState: "active", subState: "running", mainPID: 812)],
            usage: ["web": VMUsage(load1: 0.38, memTotal: 4 * gib, memUsed: 1_932_735_283, diskTotal: 40 * gib, diskUsed: 11_811_160_064)],
            selfVM: "web")
    }

    /// Log lines for the demo detail views.
    public static let logs: [LogLine] = [
        "heartbeat ok", "request GET /api/orders 200 in 41 ms", "request GET /api/orders/1182 200 in 18 ms",
        "heartbeat ok", "cache: warmed 312 keys in 0.8 s", "request POST /api/checkout 201 in 212 ms",
        "worker: email queued for order 1183", "heartbeat ok", "warn: slow query 1.4 s on orders_by_customer",
        "request GET /health 200 in 2 ms", "worker: email delivered", "heartbeat ok",
    ].enumerated().map { i, m in
        LogLine(id: i, time: String(format: "21:%02d:%02d", 2 + i, (i * 17) % 60), message: m, level: m.hasPrefix("warn") ? 2 : (m.hasPrefix("cache") ? 1 : 0))
    }
}
