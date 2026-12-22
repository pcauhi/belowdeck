import Foundation
import Testing
@testable import BelowdeckCore

@Suite struct ConfigDocumentTests {
    /// A hand-written file with a key order of its own, a comment-like key and settings Belowdeck doesn't know.
    let handWritten = """
    {
      "_comment": "My Macs",
      "poll": { "open": 5, "closed": 30, "jitter": 1.5 },
      "machines": [
        { "id": "build", "name": "Build Mac", "connection": "local", "allowActions": true, "note": "This Mac · M4 Pro", "color": "teal" },
        { "id": "server", "name": "Server", "connection": { "ssh": "server", "port": 22 }, "role": "production" },
        { "id": "laptop", "name": "Laptop", "connection": { "ssh": "laptop" }, "enabled": false }
      ],
      "launchd": { "labels": ["com.example.*", "org.example.*"] },
      "checks": [ { "name": "TEST ping", "url": "http://127.0.0.1:8080/health", "machine": "build", "timeoutNote": "x" } ],
      "future": { "nested": [1, 2.50, true, null, "é \\"q\\""] }
    }
    """

    @Test func roundTripKeepsEverything() throws {
        let doc = try ConfigDocument(data: Data(handWritten.utf8))
        let again = try ConfigDocument(data: doc.data)
        #expect(again == doc)
        let text = doc.json.formatted()
        // Order, unknown keys and number text survive.
        #expect(text.contains("\"_comment\": \"My Macs\""))
        #expect(text.range(of: "\"_comment\"")!.lowerBound < text.range(of: "\"poll\"")!.lowerBound)
        #expect(text.contains("\"jitter\": 1.5"))
        #expect(text.contains("2.50"))
        #expect(text.contains("\"color\": \"teal\""))
        #expect(text.contains("\"port\": 22"))
        #expect(text.contains("\"timeoutNote\": \"x\""))
        #expect(text.contains("é \\\"q\\\""))
        // And it still reads as the same config.
        let c = try doc.config()
        #expect(c.machines.map(\.id) == ["build", "server", "laptop"])
        #expect(c.machines[2].enabled == false)
    }

    @Test func switchingAMachineOnTouchesOnlyThatKey() throws {
        var doc = try ConfigDocument(data: Data(handWritten.utf8))
        let before = doc.json
        try doc.updateMachine(id: "laptop") { $0.enabled = true }
        let c = try doc.config()
        #expect(c.machines.first { $0.id == "laptop" }?.enabled == true)
        // Everything else is as it was.
        var expected = before
        var machines = expected["machines"]!.arrayValue!
        machines[2]["enabled"] = .bool(true)
        expected["machines"] = .array(machines)
        #expect(doc.json == expected)
    }

    @Test func editsKeepUnknownMachineKeys() throws {
        var doc = try ConfigDocument(data: Data(handWritten.utf8))
        try doc.updateMachine(id: "build") { $0.name = "Build box"; $0.allowActions = false; $0.sources = [.docker, .launchd] }
        let build = doc.json["machines"]!.arrayValue![0]
        #expect(build["color"]?.stringValue == "teal")
        #expect(build["name"]?.stringValue == "Build box")
        #expect(build["allowActions"]?.boolValue == false)
        #expect(build["sources"]?.arrayValue?.compactMap(\.stringValue) == ["docker", "launchd"])
        // Changing the role keeps the ssh object's extra keys: the connection didn't change.
        try doc.updateMachine(id: "server") { $0.role = .development }
        #expect(doc.json["machines"]!.arrayValue![1]["connection"]?["port"] == .number("22"))
        #expect(throws: ConfigDocument.EditError.self) { try doc.updateMachine(id: "nope") { _ in } }
    }

    @Test func addAndRemoveMachines() throws {
        var doc = try ConfigDocument(data: Data(handWritten.utf8))
        let id = doc.newMachineID(for: "Build Mac")
        #expect(id == "build-mac")
        doc.addMachine(Config.Machine(id: doc.newMachineID(for: "build"), name: "Second", connection: .ssh("second")))
        var c = try doc.config()
        #expect(c.machines.last?.id == "build-2")
        #expect(c.machines.last?.connection == .ssh("second"))
        #expect(c.machines.last?.allowActions == false)
        doc.removeMachine(id: "build-2")
        c = try doc.config()
        #expect(c.machines.count == 3)
    }

    @Test func checksPollAndLaunchd() throws {
        var doc = try ConfigDocument(data: Data(handWritten.utf8))
        try doc.updateCheck(at: 0) { $0.every = 30; $0.expect = 204 }
        doc.addCheck(Config.Check(name: "Docs", url: "http://127.0.0.1:8081/health"))
        doc.setPoll(open: 10)
        doc.setLaunchd(labels: ["com.example.*"])
        let c = try doc.config()
        #expect(c.checks.map(\.name) == ["TEST ping", "Docs"])
        #expect(c.checks[0].every == 30 && c.checks[0].expect == 204)
        #expect(doc.json["checks"]!.arrayValue![0]["timeoutNote"]?.stringValue == "x")
        #expect(doc.json["checks"]!.arrayValue![1]["every"] == nil)
        #expect(c.poll.open == 10 && c.poll.closed == 30)
        #expect(doc.json["poll"]?["jitter"] == .number("1.5"))
        #expect(c.launchd.labels == ["com.example.*"])
        doc.removeCheck(at: 0)
        #expect(try doc.config().checks.map(\.name) == ["Docs"])
    }

    @Test func writesABackupOnceAndRejectsInvalidConfigs() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bd-config-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(handWritten.utf8).write(to: url)

        var backedUp = false
        var doc = try ConfigFile.read(url)
        try doc.updateMachine(id: "laptop") { $0.enabled = true }
        let backup = try ConfigFile.write(doc, to: url, backup: &backedUp)
        #expect(backedUp)
        #expect(try String(contentsOf: #require(backup), encoding: .utf8) == handWritten)
        // A second change makes no second backup.
        try doc.updateMachine(id: "laptop") { $0.enabled = false }
        #expect(try ConfigFile.write(doc, to: url, backup: &backedUp) == nil)
        #expect(try ConfigFile.read(url) == doc)

        // A document that isn't a valid config is never written.
        var broken = doc
        broken.addCheck(Config.Check(name: "x", url: "y"))
        var json = broken.json
        json["machines"] = .string("oops")
        #expect(throws: (any Error).self) { try ConfigFile.write(ConfigDocument(json: json), to: url, backup: &backedUp) }
        #expect(try ConfigFile.read(url) == doc)
    }

    @Test func missingFileIsTheStarter() throws {
        let doc = try ConfigFile.read(URL(fileURLWithPath: "/nonexistent/belowdeck/config.json"))
        #expect(try doc.config().machines.map(\.id) == ["local"])
    }

    @Test func parseErrors() {
        #expect(throws: JSONValue.ParseError.self) { try JSONValue.parse(Data("{\"a\": }".utf8)) }
        #expect(throws: JSONValue.ParseError.self) { try JSONValue.parse(Data("{\"a\": 1} x".utf8)) }
        #expect(throws: JSONValue.ParseError.self) { try JSONValue.parse(Data("[1, 2".utf8)) }
    }
}
