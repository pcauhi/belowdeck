import Foundation

/// Turns the sections of one poll into a `MachineSnapshot`.
public enum Collector {
    /// - Parameters:
    ///   - previous: the last snapshot, whose slow-changing lists are kept when this poll skipped them.
    ///   - complete: false when the command timed out or failed, so sections may be missing from the end.
    public static func snapshot(from sections: [Script.Section], options: Script.Options, config: Config,
                                previous: MachineSnapshot?, took: TimeInterval = 0, complete: Bool = true) -> MachineSnapshot {
        var s = MachineSnapshot(took: took)
        let by = Dictionary(sections.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })

        // Docker
        if options.sources.contains(.docker) {
            if let ps = by["docker.ps"] {
                if ps.status == 0 {
                    s.docker = .ok
                    s.containers = DockerParser.containers(ps.output)
                    s.dockerContext = by["docker.context"]?.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    s.stats = by["docker.stats"].map { DockerParser.stats($0.output) } ?? [:]
                    if options.extras {
                        s.volumes = by["docker.volumes"].map { DockerParser.volumes($0.output) } ?? []
                        s.images = by["docker.images"].map { DockerParser.images($0.output) } ?? []
                        s.networks = by["docker.networks"].map { DockerParser.networks($0.output) } ?? []
                        s.builds = by["docker.builds"].map { DockerParser.builds($0.output) } ?? []
                    } else if let p = previous {
                        s.volumes = p.volumes; s.images = p.images; s.networks = p.networks; s.builds = p.builds
                    }
                } else if ps.status == 127 {
                    s.docker = SourceState(.missing, "Docker isn't installed")
                } else {
                    s.docker = SourceState(.notRunning, dockerMessage(ps.output))
                }
            } else {
                s.docker = SourceState(.failed, "No answer")
            }
        }

        // Lima
        if options.sources.contains(.lima) {
            if let list = by["lima.list"] {
                if list.status == 0 {
                    s.lima = .ok
                    s.vms = LimaParser.instances(list.output)
                    if let colima = by["lima.colima"], colima.status == 0 {
                        s.vms += LimaParser.instances(colima.output).map { var v = $0; v.managedBy = "Colima"; return v }
                    }
                    if options.extras {
                        s.disks = by["lima.disks"].map { LimaParser.disks($0.output) } ?? []
                        s.limaImages = by["lima.images"].map { LimaParser.cachedImages($0.output) } ?? []
                    } else if let p = previous {
                        s.disks = p.disks; s.limaImages = p.limaImages
                    }
                    s.selfVM = complete ? selfVM(s.vms, sections) : nil
                    // A self-report arrives whole, so its figures are read even when this poll didn't ask for them.
                    if options.insideVMs || s.selfVM != nil {
                        for sec in sections where sec.name == "lima.inside" {
                            guard let vm = sec.argument else { continue }
                            let (svc, usage) = sec.output.splitOnce("@@bd:usage") ?? (sec.output, "")
                            let configured = config.lima.units[vm] != nil
                            s.services += LimaParser.services(svc, vm: vm).filter { configured || !LimaParser.isStock($0.unit) }
                            s.usage[vm] = LimaParser.usage(usage.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    } else if let p = previous {
                        let running = Set(s.vms.filter(\.isRunning).map(\.name))
                        s.services = p.services.filter { running.contains($0.vm) }
                        s.usage = p.usage.filter { running.contains($0.key) }
                    }
                } else if list.status == 127 {
                    s.lima = SourceState(.missing, "Lima isn't installed")
                } else {
                    s.lima = SourceState(.failed, firstLine(list.output))
                }
            }
        }

        // launchd
        if options.sources.contains(.launchd), let list = by["launchd.list"] {
            if list.status == 0 {
                s.launchd = .ok
                let disabled = by["launchd.disabled"].map { MacParser.disabled($0.output) } ?? [:]
                s.jobs = MacParser.launchctlList(list.output)
                    .filter { config.launchd.shows($0.label) }
                    .map { var j = $0; j.disabled = disabled[$0.label]; return j }
                    .sorted { $0.label < $1.label }
            } else {
                s.launchd = SourceState(.failed, firstLine(list.output))
            }
        }

        // Ports
        if options.sources.contains(.ports), let ports = by["ports"] {
            // lsof exits 1 when nothing listens; that's still a good answer.
            s.ports = .ok
            s.listening = MacParser.listening(ports.output)
        }
        // The Mac itself. One failing command only loses its own figure, so the status is ignored.
        s.host = by["host"].map { HostParser.metrics($0.output) }
        return s
    }

    /// The VM that stands for the machine itself, when a whole answer carries no `host` section: a server's own report,
    /// or a fixed copy of the poll script that leaves it out. It must have exactly one VM and look inside it.
    static func selfVM(_ vms: [VM], _ sections: [Script.Section]) -> String? {
        guard vms.count == 1, !sections.contains(where: { $0.name == "host" }),
              sections.contains(where: { $0.name == "lima.inside" && $0.argument == vms[0].name }) else { return nil }
        return vms[0].name
    }

    static func firstLine(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Failed"
    }

    /// "Cannot connect to the Docker daemon…" → something a person can act on.
    static func dockerMessage(_ output: String) -> String {
        let o = output.lowercased()
        if o.contains("cannot connect") || o.contains("failed to connect") || o.contains("is the docker daemon running")
            || o.contains("no such file") {
            return "Docker isn't running"
        }
        return firstLine(output)
    }
}
