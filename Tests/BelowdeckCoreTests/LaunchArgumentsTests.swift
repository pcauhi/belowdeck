import Testing
@testable import BelowdeckCore

@Suite struct LaunchArgumentsTests {
    func check(_ args: String...) -> LaunchArguments { LaunchArguments.check(args) }

    @Test func startsWithNoFlagsAndWithEveryKnownOne() {
        #expect(check() == .run)
        #expect(check("--demo", "--preview-panel", "--open-panel", "--preview-dashboard", "--poll-once") == .run)
        #expect(check("--preview-settings", "about", "--config", "/tmp/c.json", "--machine", "local", "--page", "apps",
                      "--select", "x", "--tab", "Info", "--panel-detail", "y", "--appearance", "dark", "--snapshot", "/tmp") == .run)
    }

    /// macOS and Xcode pass their own single-dash settings, each with a value.
    @Test func leavesSystemSettingsAlone() {
        #expect(check("-AppleLanguages", "(pt)", "-NSDocumentRevisionsDebugMode", "YES") == .run)
        #expect(check("-psn_0_12345") == .run)
    }

    @Test func helpNeverStartsTheApp() {
        #expect(check("--help") == .help)
        #expect(check("-h") == .help)
        #expect(check("-help") == .help)
        #expect(check("--demo", "--help") == .help)
    }

    @Test func anythingElseIsRefused() {
        #expect(check("--version") == .refused("unknown option --version"))
        #expect(check("--confg", "/tmp/c.json") == .refused("unknown option --confg"))
        #expect(check("help") == .refused("unknown argument help"))
    }

    /// Without its value, --config would fall back to the real config and poll real machines.
    @Test func aFlagWithoutItsValueIsRefused() {
        #expect(check("--config") == .refused("--config needs a value"))
        #expect(check("--config", "--poll-once") == .refused("--config needs a value"))
    }
}
