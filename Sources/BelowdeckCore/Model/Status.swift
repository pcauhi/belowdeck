import Foundation

/// How healthy one thing is. Every item, machine and section boils down to one of these.
public enum Status: String, Codable, Sendable, CaseIterable {
    /// Running and healthy.
    case ok
    /// Starting, restarting or slow.
    case degraded
    /// Down, unhealthy or failed.
    case down
    /// Stopped on purpose, asleep, or a job between runs.
    case idle
    /// We couldn't tell (machine unreachable, tool missing).
    case unknown

    /// Lower sorts first: problems at the top of every list.
    public var severity: Int {
        switch self {
        case .down: return 0
        case .degraded: return 1
        case .ok: return 2
        case .idle: return 3
        case .unknown: return 4
        }
    }

    public var isProblem: Bool { self == .down || self == .degraded }

    /// Short words for a status pill.
    public var label: String {
        switch self {
        case .ok: return "Running"
        case .degraded: return "Starting"
        case .down: return "Down"
        case .idle: return "Stopped"
        case .unknown: return "Unknown"
        }
    }
}

/// What a machine is for. Production machines are always view only.
public enum Role: String, Codable, Sendable {
    case development
    case production
    case other
}
