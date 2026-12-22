import Foundation
import Testing
@testable import BelowdeckCore

private let gib: Int64 = 1 << 30

private func vm(_ name: String = "prod", cpus: Int = 2) -> VM {
    VM(name: name, state: "Running", vmType: "vz", arch: "aarch64", cpus: cpus, memory: 4 * gib, disk: 20 * gib, dir: "")
}

private func usage(load: Double = 0.5, mem: Int64 = 1 * gib, disk: Int64 = 5 * gib) -> VMUsage {
    VMUsage(load1: load, memTotal: 4 * gib, memUsed: mem, diskTotal: 20 * gib, diskUsed: disk)
}

@Suite struct SelfReportTests {
    let options = Script.Options(sources: [.lima, .docker])

    func report() throws -> String {
        let url = try #require(Bundle.module.url(forResource: "vm-report", withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func snap(_ text: String, options: Script.Options? = nil, previous: MachineSnapshot? = nil,
              complete: Bool = true) -> MachineSnapshot {
        Collector.snapshot(from: Script.sections(text), options: options ?? self.options, config: Config(), previous: previous,
                           complete: complete)
    }

    @Test func aServerThatReportsAboutItselfIsItsOnlyVM() throws {
        let s = snap(try report())
        #expect(s.selfVM == "prod")
        #expect(s.usage["prod"]?.load1 == 0.24)
    }

    @Test func itsFiguresAreReadOnEveryPoll() throws {
        // The report arrives whole whether or not this poll asked for the inside of VMs.
        let first = snap(try report())
        let newer = try report().replacingOccurrences(of: "0.24 0.10 0.03", with: "1.50 0.10 0.03")
        let s = snap(newer, options: .init(sources: [.lima, .docker], insideVMs: false), previous: first)
        #expect(s.usage["prod"]?.load1 == 1.5)
    }

    @Test func aFixedCopyOfTheMacScriptWithoutHostFiguresIsOne() throws {
        // A forced command made from an older poll script: Colima, launchd and ports are listed, `host` is not.
        let probe = try report() + "\n@@bd:begin lima.colima\n@@bd:end lima.colima 0\n@@bd:begin ports\n@@bd:end ports 1\n"
        #expect(snap(probe).selfVM == "prod")
    }

    @Test func anAnswerThatDidNotFinishIsNotOne() throws {
        // A Mac sends `host` last, so a poll that was cut off lacks it too.
        #expect(snap(try report(), complete: false).selfVM == nil)
    }

    @Test func anAnswerCutOffAfterTheListIsNotOne() throws {
        let list = try #require(try report().components(separatedBy: "@@bd:begin lima.inside").first)
        let previous = snap(try report())
        let s = snap(list, options: .init(sources: [.lima, .docker], insideVMs: false), previous: previous)
        #expect(s.selfVM == nil)
        #expect(s.usage["prod"] != nil)   // what was read before is kept
    }

    @Test func aMacIsNotOne() throws {
        let mac = try report() + "\n@@bd:begin host\n17179869184\n@@bd:end host 0\n"
        #expect(snap(mac).selfVM == nil)
    }

    @Test func aReportWithTwoVMsIsNotOne() throws {
        let two = try report().replacingOccurrences(
            of: "@@bd:end lima.list 0",
            with: "{\"name\": \"other\", \"status\": \"Running\", \"cpus\": 1}\n@@bd:end lima.list 0")
        #expect(snap(two).selfVM == nil)
    }
}

@Suite struct ServerFiguresModelTests {
    @Test func loadMemoryAndDiskFromTheHistory() {
        let f = ServerFigures(vm: vm(), history: [usage(load: 0.5, mem: 1 * gib, disk: 5 * gib),
                                                  usage(load: 0.24, mem: 2 * gib, disk: 10 * gib)])
        #expect(f.source == "Inside the VM prod")
        #expect(f.graphs.map(\.name) == ["Load", "Memory", "Disk"])
        #expect(f.graphs.map(\.value) == ["0.24", "50%", "50%"])
        #expect(f.graphs.map(\.detail) == ["2 CPUs", "2 GiB of 4 GiB", "10 GiB free"])
        #expect(f.graphs[0].points == [0.5, 0.24])
        #expect(f.graphs[1].points == [25, 50])
        #expect(f.graphs[2].points == [25, 50])
        #expect(f.graphs.allSatisfy { !$0.alert })
    }

    @Test func theScaleIsFixedSoAFlatLineMeansSomething() {
        let f = ServerFigures(vm: vm(), history: [usage(load: 0.1)])
        #expect(f.graphs.map(\.top) == [2, 100, 100])
    }

    @Test func loadAboveTheCoresRaisesTheScale() {
        #expect(ServerFigures(vm: vm(), history: [usage(load: 5), usage(load: 1)]).graphs[0].top == 5)
    }

    @Test func nearlyFullIsFlagged() {
        let f = ServerFigures(vm: vm(), history: [usage(mem: 4 * gib * 9 / 10, disk: 19 * gib)])
        #expect(f.graphs.map(\.alert) == [false, true, true])
    }

    @Test func aFigureThatWasNotReadIsNotZero() {
        let f = ServerFigures(vm: vm(), history: [VMUsage(load1: 0.2, memTotal: 0, memUsed: 0, diskTotal: 0, diskUsed: 0)])
        #expect(f.graphs.map(\.value) == ["0.20", nil, nil])
        #expect(f.graphs[1].points.isEmpty)
    }

    @Test func nothingReadYet() {
        let f = ServerFigures(vm: vm(), history: [])
        #expect(f.graphs.isEmpty)
    }
}

@Suite struct DemoServerTests {
    @Test func theDemoShowsAServerThatReportsAboutItself() throws {
        let m = try #require(Demo.config.machines.first { $0.id == "web" })
        let s = Demo.snapshot(for: m.id)
        let name = try #require(s.selfVM)
        #expect(s.vms.map(\.name) == [name])
        #expect(s.usage[name] != nil)
        #expect(s.host == nil)
    }
}
