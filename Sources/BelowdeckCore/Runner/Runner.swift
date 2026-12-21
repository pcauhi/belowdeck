import Foundation

public struct RunResult: Sendable {
    public var stdout: String
    public var stderr: String
    public var status: Int32
    public var timedOut: Bool

    public init(stdout: String, stderr: String = "", status: Int32 = 0, timedOut: Bool = false) {
        self.stdout = stdout; self.stderr = stderr; self.status = status; self.timedOut = timedOut
    }
}

/// Runs a shell script on a machine: this Mac, or another one over SSH.
public protocol Runner: Sendable {
    func run(_ script: String, timeout: TimeInterval) async -> RunResult
}

/// Quotes a value for a POSIX shell. Every name that ends up in a command goes through this.
public func shellQuote(_ s: String) -> String {
    if !s.isEmpty, s.allSatisfy({ $0.isLetter || $0.isNumber || "-_./:@%+=,".contains($0) }), s.allSatisfy(\.isASCII) {
        return s
    }
    return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// Runs `/bin/sh -s` on this Mac with the script on stdin.
public struct LocalRunner: Runner {
    public init() {}

    public func run(_ script: String, timeout: TimeInterval) async -> RunResult {
        await Exec.run("/bin/sh", ["-s"], stdin: script, timeout: timeout)
    }
}

/// Runs `/bin/sh -s` on another Mac through `/usr/bin/ssh`, so your `~/.ssh/config`, keys and agent apply.
///
/// BatchMode means it never asks for a password: an unreachable or locked machine simply fails.
/// ControlMaster keeps one connection open between polls, so a poll costs one round trip.
public struct SSHRunner: Runner {
    public let host: String

    public init(host: String) { self.host = host }

    public static var controlDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Belowdeck")
    }

    public var arguments: [String] {
        try? FileManager.default.createDirectory(at: Self.controlDirectory, withIntermediateDirectories: true)
        return [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5",
            "-o", "ServerAliveInterval=10",
            "-o", "ServerAliveCountMax=2",
            "-o", "ControlMaster=auto",
            "-o", "ControlPath=\(Self.controlDirectory.path)/cm-%C",
            "-o", "ControlPersist=120",
            "-T",
            host,
            "/bin/sh -s",
        ]
    }

    public func run(_ script: String, timeout: TimeInterval) async -> RunResult {
        await Exec.run("/usr/bin/ssh", arguments, stdin: script, timeout: timeout)
    }
}

enum Exec {
    static func run(_ path: String, _ args: [String], stdin: String, timeout: TimeInterval) async -> RunResult {
        await withCheckedContinuation { (cont: CheckedContinuation<RunResult, Never>) in
            DispatchQueue.global(qos: .utility).async {
                cont.resume(returning: runBlocking(path, args, stdin: stdin, timeout: timeout))
            }
        }
    }

    private static func runBlocking(_ path: String, _ args: [String], stdin: String, timeout: TimeInterval) -> RunResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
        p.environment = env
        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = errPipe
        do { try p.run() } catch {
            return RunResult(stdout: "", stderr: "\(path): \(error.localizedDescription)", status: 127)
        }

        // Read both pipes on their own threads so a full pipe never blocks the child.
        var out = Data(), err = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { out = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { err = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }

        inPipe.fileHandleForWriting.write(Data(stdin.utf8))
        try? inPipe.fileHandleForWriting.close()

        var timedOut = false
        if group.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            p.terminate()
            if group.wait(timeout: .now() + 2) == .timedOut { kill(p.processIdentifier, SIGKILL); group.wait() }
        }
        p.waitUntilExit()
        return RunResult(stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self),
                         status: timedOut ? -1 : p.terminationStatus, timedOut: timedOut)
    }
}
