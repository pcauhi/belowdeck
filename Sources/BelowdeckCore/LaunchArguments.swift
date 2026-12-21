/// What to do with the command line, decided before anything is read or polled. The app polls real machines as soon
/// as it starts, so a flag it doesn't understand must stop it, not be ignored.
public enum LaunchArguments: Equatable, Sendable {
    case run
    case help
    case refused(String)

    static let switches: Set = ["--demo", "--preview-panel", "--open-panel", "--preview-dashboard", "--poll-once"]
    static let valued: Set = ["--preview-settings", "--config", "--machine", "--page", "--select", "--tab",
                              "--panel-detail", "--appearance", "--snapshot"]

    public static let usage = """
    Belowdeck is a menu bar app: open it without options.
    For development: \((switches.sorted() + valued.sorted().map { "\($0) <value>" }).joined(separator: ", "))
    """

    /// `arguments` without the program's own path.
    public static func check(_ arguments: [String]) -> LaunchArguments {
        if arguments.contains(where: { ["--help", "-help", "-h"].contains($0) }) { return .help }
        var rest = arguments[...]
        while let a = rest.popFirst() {
            if switches.contains(a) { continue }
            if valued.contains(a) {
                guard let value = rest.popFirst(), !value.hasPrefix("--") else { return .refused("\(a) needs a value") }
            } else if a.hasPrefix("--") {
                return .refused("unknown option \(a)")
            } else if a.hasPrefix("-") {
                // A single-dash setting from macOS or Xcode, such as -AppleLanguages, and its value.
                if let next = rest.first, !next.hasPrefix("-") { rest.removeFirst() }
            } else {
                return .refused("unknown argument \(a)")
            }
        }
        return .run
    }
}
