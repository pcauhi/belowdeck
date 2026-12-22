import Foundation

/// How busy a Mac itself is. A figure that could not be read is nil, never zero.
public struct HostMetrics: Sendable, Hashable, Codable {
    public var cpu: Double?
    public var gpu: Double?
    public var memTotal: Int64?
    public var memFreePercent: Int?
    public var diskUsed: Int64?
    public var diskFree: Int64?

    public init(cpu: Double? = nil, gpu: Double? = nil, memTotal: Int64? = nil, memFreePercent: Int? = nil,
                diskUsed: Int64? = nil, diskFree: Int64? = nil) {
        self.cpu = cpu; self.gpu = gpu; self.memTotal = memTotal; self.memFreePercent = memFreePercent
        self.diskUsed = diskUsed; self.diskFree = diskFree
    }

    public var memUsedPercent: Int? { memFreePercent.map { 100 - $0 } }

    /// Rounded up, as `df` shows its Capacity column.
    public var diskUsedPercent: Int? {
        guard let used = diskUsed, let free = diskFree, used >= 0, free >= 0 else { return nil }
        let total = Double(used) + Double(free)
        return total > 0 ? Int((Double(used) * 100 / total).rounded(.up)) : nil
    }

    public var diskFull: Bool { (diskUsedPercent ?? 0) > 90 }
    public var memoryShort: Bool { memFreePercent.map { $0 <= 10 } ?? false }
}

/// What on a Mac needs you. A dip or a wobble around a limit mustn't flicker the icon: memory warns after three
/// short readings in a row, and either warning clears only after three good ones.
public struct HostWarning: Sendable, Equatable {
    private var shortReadings = 0
    private var goodMemory = 0
    private var goodDisk = 0
    public private(set) var disk = false
    public private(set) var memory = false

    public init() {}

    public var active: Bool { disk || memory }

    public var text: String? {
        switch (disk, memory) {
        case (true, true): return "Disk almost full · memory short"
        case (true, false): return "Disk almost full"
        case (false, true): return "Memory short"
        case (false, false): return nil
        }
    }

    /// nil (the machine didn't answer) clears everything. A figure that is missing changes nothing.
    public mutating func update(_ m: HostMetrics?) {
        guard let m else { self = HostWarning(); return }
        if m.diskUsedPercent != nil {
            if m.diskFull {
                disk = true; goodDisk = 0
            } else if disk {
                goodDisk += 1
                if goodDisk >= 3 { disk = false }
            }
        }
        if m.memFreePercent != nil {
            if m.memoryShort {
                goodMemory = 0
                shortReadings = min(shortReadings + 1, 3)
                if shortReadings >= 3 { memory = true }
            } else {
                shortReadings = 0
                if memory {
                    goodMemory += 1
                    if goodMemory >= 3 { memory = false }
                }
            }
        }
    }
}
