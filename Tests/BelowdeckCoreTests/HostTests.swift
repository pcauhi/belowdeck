import Foundation
import Testing
@testable import BelowdeckCore

private let sample = """
"Device Utilization %"=12
"Device Utilization %"=44
CPU usage: 50.0% user, 50.0% sys, 0.0% idle
CPU usage: 12.99% user, 8.15% sys, 78.86% idle 
25769803776
The system has 25769803776 (1572864 pages with a page size of 16384).
System-wide memory free percentage: 41%
Filesystem   1024-blocks      Used Available Capacity iused ifree %iused  Mounted on
/dev/disk3s1   482344960 102760448 355467264    23%  877000 3600000000    0%   /System/Volumes/Data
"""

@Suite struct HostParserTests {
    @Test func readsAll() {
        let m = HostParser.metrics(sample)
        #expect(abs((m.cpu ?? 0) - 21.14) < 0.01)   // the last CPU line: 100 - idle
        #expect(m.gpu == 44)
        #expect(m.memTotal == 25_769_803_776)
        #expect(m.memUsedPercent == 59)
        #expect(m.diskUsed == Int64(105_226_698_752))   // 102,760,448 KiB
        #expect(m.diskFree == Int64(363_998_478_336))   // 355,467,264 KiB
        #expect(m.diskUsedPercent == 23)
    }

    @Test func missingIsNil() {
        let m = HostParser.metrics("System-wide memory free percentage: 41%")
        #expect(m.cpu == nil && m.gpu == nil && m.diskFree == nil && m.memTotal == nil)
        #expect(m.memFreePercent == 41)
        #expect(m.diskUsedPercent == nil)
        #expect(!m.diskFull)
    }

    @Test func thresholds() {
        #expect(!HostMetrics(diskUsed: 90, diskFree: 10).diskFull)
        #expect(HostMetrics(diskUsed: 91, diskFree: 9).diskFull)
        #expect(HostMetrics(memFreePercent: 10).memoryShort)
        #expect(!HostMetrics(memFreePercent: 11).memoryShort)
        #expect(!HostMetrics().memoryShort)
    }
}

@Suite struct HostPollTests {
    @Test func scriptReadsHost() {
        let s = Script.poll(.init())
        #expect(s.contains("@@bd:begin host"))
        #expect(!s.contains("sudo"))
    }

    @Test func collectsHost() {
        func snap(_ sections: [Script.Section]) -> MachineSnapshot {
            Collector.snapshot(from: sections, options: .init(), config: Config(), previous: nil)
        }
        let host = Script.Section(name: "host", argument: nil, output: sample, status: 1)
        #expect(snap([host]).host?.gpu == 44)   // a failed last command keeps the rest
        #expect(snap([]).host == nil)
        #expect(MachineSnapshot.unreachable("x").host == nil)
    }
}

@Suite struct HostWarningTests {
    @Test func memoryWarnsAfterThreeAndClears() {
        var w = HostWarning()
        let short = HostMetrics(memFreePercent: 5)
        w.update(short); w.update(short)
        #expect(!w.memory)
        w.update(short)
        #expect(w.memory)
        w.update(nil)
        #expect(!w.active)
        w.update(HostMetrics(diskUsed: 95, diskFree: 5))
        #expect(w.disk && w.active)   // a disk warns at once
    }
}

@Suite struct HostWarningClearingTests {
    let good = HostMetrics(memFreePercent: 40, diskUsed: 50, diskFree: 50)
    let bad = HostMetrics(memFreePercent: 5, diskUsed: 95, diskFree: 5)

    func warned() -> HostWarning {
        var w = HostWarning()
        for _ in 0..<3 { w.update(bad) }
        return w
    }

    @Test func clearsOnlyAfterThreeGoodReadings() {
        var w = warned()
        w.update(good); w.update(good)
        #expect(w.disk && w.memory)
        w.update(bad)                       // back again: the count starts over
        w.update(good); w.update(good)
        #expect(w.disk && w.memory)
        w.update(good)
        #expect(!w.active)
    }

    @Test func aMissingFigureKeepsTheWarning() {
        var w = warned()
        for _ in 0..<5 { w.update(HostMetrics()) }
        #expect(w.disk && w.memory)
    }

    @Test func saysWhy() {
        #expect(HostWarning().text == nil)
        #expect(warned().text == "Disk almost full · memory short")
        var disk = HostWarning()
        disk.update(HostMetrics(diskUsed: 95, diskFree: 5))
        #expect(disk.text == "Disk almost full")
        var mem = HostWarning()
        for _ in 0..<3 { mem.update(HostMetrics(memFreePercent: 5)) }
        #expect(mem.text == "Memory short")
    }
}

@Suite struct HostileHostTests {
    @Test func absurdDiskFiguresDoNotCrash() {
        let h = HostParser.metrics("/dev/disk3s5 1 9223372036854775807 1 1% 0 0 0% /System/Volumes/Data")
        #expect(h.diskUsed == nil)
        #expect(HostMetrics(diskUsed: .max, diskFree: .max).diskFull == false)
    }

    @Test func onlyThePercentageIsReadAsFreeMemory() {
        #expect(HostParser.metrics("System-wide memory free percentage: 1 of 2: 12%").memFreePercent == 12)
        #expect(HostParser.metrics("System-wide memory free percentage: 4000%").memFreePercent == nil)
    }
}
