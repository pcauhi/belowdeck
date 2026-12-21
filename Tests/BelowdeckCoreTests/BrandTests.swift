import Foundation
import Testing
@testable import BelowdeckCore

@Suite struct BrandTests {
    @Test func images() {
        #expect(Brands.forImage("postgres:17")?.id == "postgresql")
        #expect(Brands.forImage("pgvector/pgvector:pg17")?.id == "postgresql")
        // The tag never counts: this is Redis, not Alpine.
        #expect(Brands.forImage("redis:7-alpine")?.id == "redis")
        #expect(Brands.forImage("docker.io/library/nginx:1.27")?.id == "nginx")
        #expect(Brands.forImage("mattermost/mattermost-team-edition:10.5")?.id == "mattermost")
        #expect(Brands.forImage("ghcr.io/tailscale/tailscale:latest")?.id == "tailscale")
        #expect(Brands.forImage("node:22-slim")?.id == "nodedotjs")
        #expect(Brands.forImage("python:3.12")?.id == "python")
        #expect(Brands.forImage("ubuntu:24.04")?.id == "ubuntu")
        #expect(Brands.forImage("cloudflare/cloudflared")?.id == "cloudflare")
        #expect(Brands.forImage("ollama/ollama@sha256:abc")?.id == "ollama")
        // The registry host is not a namespace.
        #expect(Brands.forImage("registry.redis.example/app:1") == nil)
        #expect(Brands.forImage("example/shop-api:dev") == nil)
        #expect(Brands.forImage("axllent/mailpit:latest") == nil)
    }

    @Test func containers() {
        // The image wins over the container's own name.
        #expect(Brands.forContainer(name: "shop-redis-test", image: "redis:7-alpine")?.id == "redis")
        #expect(Brands.forContainer(name: "shop-db", image: "example/db:1") == nil)
    }

    @Test func jobs() {
        // The program named in the label wins over its owner.
        #expect(Brands.forJob(label: "com.example.colima")?.id == "colima")
        #expect(Brands.forJob(label: "com.example.dev-postgres")?.id == "postgresql")
        #expect(Brands.forJob(label: "com.example.pg17-test")?.id == "postgresql")
        #expect(Brands.forJob(label: "com.ollama.ollama")?.id == "ollama")
        #expect(Brands.forJob(label: "homebrew.mxcl.postgresql@17")?.id == "postgresql")
        #expect(Brands.forJob(label: "homebrew.mxcl.unbound")?.id == "homebrew")
        #expect(Brands.forJob(label: "com.apple.Finder")?.id == "apple")
        #expect(Brands.forJob(label: "com.docker.vmnetd")?.id == "docker")
        #expect(Brands.forJob(label: "com.openssh.ssh-agent") == nil)
        #expect(Brands.forJob(label: "com.example.notes-snapshot") == nil)
    }

    @Test func unitsAndVMs() {
        #expect(Brands.forUnit("hermes-gateway.service")?.id == "hermes")
        #expect(Brands.forUnit("tailscaled.service")?.id == "tailscale")
        #expect(Brands.forUnit("cron.service") == nil)
        #expect(Brands.forVM(name: "colima", osName: "Ubuntu", managedBy: "Colima", mainUnit: nil)?.id == "colima")
        #expect(Brands.forVM(name: "dev-box", osName: "Ubuntu 24.04 LTS", managedBy: nil, mainUnit: "hermes-gateway.service")?.id == "hermes")
        #expect(Brands.forVM(name: "agent", osName: "Ubuntu 24.04 LTS", managedBy: nil, mainUnit: nil)?.id == "ubuntu")
        #expect(Brands.forVM(name: "box", osName: nil, managedBy: nil, mainUnit: nil) == nil)
    }

    @Test func tools() {
        #expect(Brands.forTool("Docker · Colima").map(\.id) == ["docker", "colima"])
        #expect(Brands.forTool("Lima").map(\.id) == ["lima"])
        #expect(Brands.forTool("launchd").map(\.id) == ["apple"])
        #expect(Brands.forTool("HTTP").isEmpty)
    }

    /// Every mark in the list ships a file, and every file is in the list and the NOTICE.
    @Test func everyMarkHasAFileAndANotice() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Brands")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let notice = try String(contentsOf: dir.appendingPathComponent("NOTICE.md"), encoding: .utf8)
        for b in Brands.all {
            switch b.style {
            case .mono, .icon, .color(adaptive: false):
                #expect(files.contains { $0.hasPrefix(b.id + ".") }, "missing file for \(b.id)")
            case .color(adaptive: true):
                #expect(files.contains { $0.hasPrefix(b.id + "-light.") }, "missing light file for \(b.id)")
                #expect(files.contains { $0.hasPrefix(b.id + "-dark.") }, "missing dark file for \(b.id)")
            }
            #expect(notice.contains("`\(b.id)`"), "\(b.id) is not in NOTICE.md")
        }
        for f in files where f != "NOTICE.md" {
            let id = f.split(separator: ".")[0].replacingOccurrences(of: "-light", with: "").replacingOccurrences(of: "-dark", with: "")
                .replacingOccurrences(of: "-wordmark", with: "")
            #expect(Brands.brand(id) != nil, "\(f) is not in Brands.all")
        }
    }
}
