import Foundation

/// `config.json` as written on disk, for the Settings window. Each change touches only the keys it changes:
/// key order, number formatting and keys Belowdeck doesn't know are kept, so the file stays the one you edit by hand.
public struct ConfigDocument: Equatable, Sendable {
    public private(set) var json: JSONValue

    public init(json: JSONValue) {
        if case .object = json { self.json = json } else { self.json = .object([]) }
    }

    /// The defaults a missing file stands for: this Mac only.
    public static var starter: ConfigDocument {
        var d = ConfigDocument(json: .object([]))
        d.json["machines"] = .array([Self.encode(Config.Machine.thisMac)])
        return d
    }

    public init(data: Data) throws {
        self.init(json: try JSONValue.parse(data))
    }

    /// The typed config this document stands for. Throws when a hand edit left it invalid.
    public func config() throws -> Config { try Config.decode(data) }

    public var data: Data { Data(json.formatted().utf8) }

    // MARK: Machines

    private var machineObjects: [JSONValue] {
        get { json["machines"]?.arrayValue ?? [] }
        set { json["machines"] = .array(newValue) }
    }

    /// Changes one machine. Only fields that really change are written.
    public mutating func updateMachine(id: String, _ change: (inout Config.Machine) -> Void) throws {
        var objects = machineObjects
        guard let i = objects.firstIndex(where: { $0["id"]?.stringValue == id }) else { throw EditError.noMachine(id) }
        let old = try JSONDecoder().decode(Config.Machine.self, from: Data(objects[i].formatted().utf8))
        var new = old
        change(&new)
        var o = objects[i]
        if new.id != old.id { o["id"] = .string(new.id) }
        if new.name != old.name { o["name"] = .string(new.name) }
        if new.connection != old.connection { o["connection"] = Self.encode(new.connection) }
        if new.role != old.role { o["role"] = .string(new.role.rawValue) }
        if new.enabled != old.enabled { o["enabled"] = .bool(new.enabled) }
        if new.allowActions != old.allowActions { o["allowActions"] = .bool(new.allowActions) }
        if new.note != old.note { o["note"] = new.note.flatMap { $0.isEmpty ? nil : JSONValue.string($0) } }
        if new.sources != old.sources {
            o["sources"] = Set(new.sources) == Set(Config.Source.allCases) ? nil : .array(new.sources.map { .string($0.rawValue) })
        }
        objects[i] = o
        machineObjects = objects
    }

    public mutating func addMachine(_ m: Config.Machine) {
        machineObjects = machineObjects + [Self.encode(m)]
    }

    public mutating func removeMachine(id: String) {
        machineObjects = machineObjects.filter { $0["id"]?.stringValue != id }
    }

    /// A free id made from a name: "Build Mac" → "build-mac", then "build-mac-2".
    public func newMachineID(for name: String) -> String {
        let base = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "-")
        let root = base.isEmpty ? "machine" : base
        let taken = Set(machineObjects.compactMap { $0["id"]?.stringValue })
        if !taken.contains(root) { return root }
        var n = 2
        while taken.contains("\(root)-\(n)") { n += 1 }
        return "\(root)-\(n)"
    }

    static func encode(_ c: Config.Connection) -> JSONValue {
        switch c {
        case .local: return .string("local")
        case .ssh(let h): return .object([("ssh", .string(h))])
        }
    }

    static func encode(_ m: Config.Machine) -> JSONValue {
        var o = JSONValue.object([("id", .string(m.id)), ("name", .string(m.name)), ("connection", encode(m.connection))])
        if m.role != .development { o["role"] = .string(m.role.rawValue) }
        if !m.enabled { o["enabled"] = .bool(false) }
        if m.allowActions { o["allowActions"] = .bool(true) }
        if let note = m.note, !note.isEmpty { o["note"] = .string(note) }
        if Set(m.sources) != Set(Config.Source.allCases) { o["sources"] = .array(m.sources.map { .string($0.rawValue) }) }
        return o
    }

    // MARK: Polling

    public mutating func setPoll(open: Double? = nil, closed: Double? = nil) {
        var p = json["poll"] ?? .object([])
        if let open { p["open"] = .number(open) }
        if let closed { p["closed"] = .number(closed) }
        json["poll"] = p
    }

    // MARK: Checks

    private var checkObjects: [JSONValue] {
        get { json["checks"]?.arrayValue ?? [] }
        set { json["checks"] = .array(newValue) }
    }

    public mutating func updateCheck(at index: Int, _ change: (inout Config.Check) -> Void) throws {
        var objects = checkObjects
        guard objects.indices.contains(index) else { throw EditError.noCheck(index) }
        let old = try JSONDecoder().decode(Config.Check.self, from: Data(objects[index].formatted().utf8))
        var new = old
        change(&new)
        var o = objects[index]
        if new.name != old.name { o["name"] = .string(new.name) }
        if new.url != old.url { o["url"] = .string(new.url) }
        if new.machine != old.machine { o["machine"] = new.machine.map(JSONValue.string) }
        if new.expect != old.expect { o["expect"] = new.expect == 200 ? nil : .number(new.expect) }
        if new.every != old.every { o["every"] = new.every == 60 ? nil : .number(new.every) }
        objects[index] = o
        checkObjects = objects
    }

    public mutating func addCheck(_ c: Config.Check) {
        var o = JSONValue.object([("name", .string(c.name)), ("url", .string(c.url))])
        if let m = c.machine { o["machine"] = .string(m) }
        if c.expect != 200 { o["expect"] = .number(c.expect) }
        if c.every != 60 { o["every"] = .number(c.every) }
        checkObjects = checkObjects + [o]
    }

    public mutating func removeCheck(at index: Int) {
        var objects = checkObjects
        guard objects.indices.contains(index) else { return }
        objects.remove(at: index)
        checkObjects = objects
    }

    // MARK: launchd

    public mutating func setLaunchd(labels: [String]? = nil, hide: [String]? = nil) {
        var l = json["launchd"] ?? .object([])
        if let labels { l["labels"] = .array(labels.map(JSONValue.string)) }
        if let hide { l["hide"] = hide.isEmpty && l["hide"] == nil ? nil : .array(hide.map(JSONValue.string)) }
        json["launchd"] = l
    }

    public enum EditError: Error, CustomStringConvertible {
        case noMachine(String), noCheck(Int)
        public var description: String {
            switch self {
            case .noMachine(let id): return "No machine with id \"\(id)\" in config.json"
            case .noCheck(let i): return "No check number \(i + 1) in config.json"
            }
        }
    }
}

/// Reads and writes `config.json` for the Settings window.
public enum ConfigFile {
    /// Reads the file, or the starter config when there is none yet.
    public static func read(_ url: URL) throws -> ConfigDocument {
        guard FileManager.default.fileExists(atPath: url.path) else { return .starter }
        return try ConfigDocument(data: Data(contentsOf: url))
    }

    /// Checks the document is a valid config, keeps a copy of the file as it was before the first change this
    /// session (`config.backup-<time>.json`, next to it), then writes atomically. Returns the backup's URL when it
    /// made one.
    @discardableResult
    public static func write(_ doc: ConfigDocument, to url: URL, backup: inout Bool, now: Date = Date()) throws -> URL? {
        _ = try doc.config()
        var made: URL?
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !backup, fm.fileExists(atPath: url.path) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd-HHmmss"
            let b = url.deletingLastPathComponent().appendingPathComponent("config.backup-\(f.string(from: now)).json")
            if !fm.fileExists(atPath: b.path) { try fm.copyItem(at: url, to: b) }
            made = b
        }
        backup = true
        try doc.data.write(to: url, options: .atomic)
        return made
    }
}
