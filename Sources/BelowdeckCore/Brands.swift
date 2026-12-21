import Foundation

/// A product mark Belowdeck can show next to a name. The vector or image files live in `Resources/Brands`;
/// sources and licences are in `Resources/Brands/NOTICE.md`.
public struct Brand: Sendable, Hashable, Identifiable {
    public enum Style: Sendable, Hashable {
        /// One flat colour (Simple Icons). Drawn as a template in the brand colour, or in the label colour
        /// where the brand colour has too little contrast (black marks in dark mode).
        case mono(hex: UInt32)
        /// Several colours. Ships as `<id>-light` and `<id>-dark` files when the ink must flip for dark mode.
        case color(adaptive: Bool)
        /// An app icon that fills its tile.
        case icon
    }

    /// The file name without extension, and the key used in mappings.
    public let id: String
    public let title: String
    public let style: Style
    /// Set for your own marks: where the files are. Built-in marks ship inside the app.
    public var folder: URL?

    public init(_ id: String, _ title: String, _ style: Style) {
        self.id = id; self.title = title; self.style = style
    }
}

public enum Brands {
    public static let all: [Brand] = [
        Brand("docker", "Docker", .mono(hex: 0x2496ED)),
        Brand("apple", "Apple", .mono(hex: 0x000000)),
        Brand("lima", "Lima", .color(adaptive: true)),
        Brand("colima", "Colima", .color(adaptive: true)),
        Brand("hermes", "Hermes Agent", .icon),
        Brand("postgresql", "PostgreSQL", .mono(hex: 0x4169E1)),
        Brand("redis", "Redis", .mono(hex: 0xFF4438)),
        Brand("mattermost", "Mattermost", .mono(hex: 0x0058CC)),
        Brand("tailscale", "Tailscale", .mono(hex: 0x242424)),
        Brand("nginx", "NGINX", .mono(hex: 0x009639)),
        Brand("nodedotjs", "Node.js", .mono(hex: 0x5FA04E)),
        Brand("python", "Python", .mono(hex: 0x3776AB)),
        Brand("ubuntu", "Ubuntu", .mono(hex: 0xE95420)),
        Brand("debian", "Debian", .mono(hex: 0xA81D33)),
        Brand("alpinelinux", "Alpine Linux", .mono(hex: 0x0D597F)),
        Brand("linux", "Linux", .mono(hex: 0x000000)),
        Brand("homebrew", "Homebrew", .mono(hex: 0xFBB040)),
        Brand("ollama", "Ollama", .mono(hex: 0x000000)),
        Brand("caddy", "Caddy", .mono(hex: 0x1F88C0)),
        Brand("traefikproxy", "Traefik Proxy", .mono(hex: 0x24A1C1)),
        Brand("grafana", "Grafana", .mono(hex: 0xF46800)),
        Brand("prometheus", "Prometheus", .mono(hex: 0xE6522C)),
        Brand("mysql", "MySQL", .mono(hex: 0x4479A1)),
        Brand("mariadb", "MariaDB", .mono(hex: 0x003545)),
        Brand("mongodb", "MongoDB", .mono(hex: 0x47A248)),
        Brand("rabbitmq", "RabbitMQ", .mono(hex: 0xFF6600)),
        Brand("minio", "MinIO", .mono(hex: 0xC72E49)),
        Brand("elasticsearch", "Elasticsearch", .mono(hex: 0x005571)),
        Brand("cloudflare", "Cloudflare", .mono(hex: 0xF38020)),
        Brand("gitea", "Gitea", .mono(hex: 0x609926)),
        Brand("n8n", "n8n", .mono(hex: 0xFF91AC)),
        Brand("deno", "Deno", .mono(hex: 0x000000)),
        Brand("bun", "Bun", .mono(hex: 0x000000)),
        Brand("googlechrome", "Google Chrome", .mono(hex: 0x4285F4)),
        Brand("sqlite", "SQLite", .mono(hex: 0x003B57)),
        Brand("supabase", "Supabase", .mono(hex: 0x3FCF8E)),
        Brand("go", "Go", .mono(hex: 0x00ADD8)),
        Brand("meilisearch", "Meilisearch", .mono(hex: 0xFF5CAA)),
        Brand("puppeteer", "Puppeteer", .mono(hex: 0x40B5A4)),
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func brand(_ id: String) -> Brand? { byID[id] }

    /// Words that name a product, as they appear in image names, container names, launchd labels and units.
    static let keywords: [String: String] = [
        "docker": "docker", "dockerd": "docker", "containerd": "docker",
        "lima": "lima", "limactl": "lima",
        "colima": "colima",
        "hermes": "hermes",
        "postgres": "postgresql", "postgresql": "postgresql", "postgis": "postgresql", "pgvector": "postgresql",
        "redis": "redis",
        "mattermost": "mattermost",
        "tailscale": "tailscale", "tailscaled": "tailscale",
        "nginx": "nginx",
        "node": "nodedotjs", "nodejs": "nodedotjs",
        "python": "python", "python3": "python",
        "ubuntu": "ubuntu",
        "debian": "debian",
        "alpine": "alpinelinux",
        "homebrew": "homebrew", "brew": "homebrew",
        "ollama": "ollama",
        "caddy": "caddy",
        "traefik": "traefikproxy",
        "grafana": "grafana",
        "prometheus": "prometheus",
        "mysql": "mysql",
        "mariadb": "mariadb",
        "mongo": "mongodb", "mongodb": "mongodb",
        "rabbitmq": "rabbitmq",
        "minio": "minio",
        "elasticsearch": "elasticsearch",
        "cloudflared": "cloudflare", "cloudflare": "cloudflare",
        "gitea": "gitea",
        "n8n": "n8n", "n8nio": "n8n",
        "deno": "deno", "denoland": "deno",
        "bun": "bun",
        "chrome": "googlechrome", "chromium": "googlechrome",
        "sqlite": "sqlite",
        "supabase": "supabase",
        "golang": "go",
        "meilisearch": "meilisearch", "getmeili": "meilisearch",
        "puppeteer": "puppeteer",
    ]

    /// Your own marks, read once at launch from `~/Library/Application Support/Belowdeck/Brands`.
    public static let yours = custom(in: Config.directory.appendingPathComponent("Brands"))

    /// `acme.svg` marks every name containing the word "acme". `acme-light` and `acme-dark` make one mark that
    /// follows the appearance. SVG, PNG and PDF; a name of more than one word is ignored.
    public static func custom(in folder: URL) -> [String: Brand] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let stems = Set(files.compactMap { file -> String? in
            let name = file as NSString
            guard ["svg", "png", "pdf"].contains(name.pathExtension.lowercased()) else { return nil }
            return name.deletingPathExtension.lowercased()
        })
        var marks: [String: Brand] = [:]
        for stem in stems.sorted(by: { $0.count < $1.count }) {   // "acme" first, so a light/dark pair replaces it
            var word = stem
            var adaptive = false
            if stem.hasSuffix("-light"), stems.contains(stem.dropLast(6) + "-dark") {
                word = String(stem.dropLast(6))
                adaptive = true
            }
            guard words(word) == [word] else { continue }
            var mark = Brand(word, word.capitalized, .color(adaptive: adaptive))
            mark.folder = folder
            marks[word] = mark
        }
        return marks
    }

    /// Lower-case words of a name: `ghcr.io/acme/shop-api:1.2` → `ghcr io acme shop api 1 2`.
    static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// The first word that names a product. `pg`, `pg17` and the like read as PostgreSQL.
    static func match(_ words: [String], custom: [String: Brand] = yours) -> Brand? {
        for w in words {
            if let mine = custom[w] { return mine }
            if let id = keywords[w] { return byID[id] }
            if w.hasPrefix("pg"), w.count <= 4, w.dropFirst(2).allSatisfy(\.isNumber) { return byID["postgresql"] }
        }
        return nil
    }

    /// Any name or text: the first word in it that names a product.
    public static func match(_ text: String) -> Brand? { match(words(text)) }

    /// A container image: the repository's own name first, then its namespace. The tag never counts, so
    /// `redis:7-alpine` is Redis, not Alpine.
    public static func forImage(_ image: String) -> Brand? {
        var ref = image
        if let at = ref.firstIndex(of: "@") { ref = String(ref[..<at]) }
        let parts = ref.split(separator: "/").map(String.init)
        guard var last = parts.last else { return nil }
        if let colon = last.firstIndex(of: ":") { last = String(last[..<colon]) }
        if let b = match(words(last)) { return b }
        // Namespaces, nearest first; the registry host is skipped.
        for ns in parts.dropLast().reversed() where !ns.contains(".") {
            if let b = match(words(ns)) { return b }
        }
        return nil
    }

    /// A container: its image, then its own name.
    public static func forContainer(name: String, image: String) -> Brand? {
        forImage(image) ?? match(words(name))
    }

    /// A launchd job. The program in the label wins over the reverse-DNS owner, so `com.example.colima` is Colima;
    /// a label with no known program falls back to its owner (Apple, Homebrew).
    public static func forJob(label: String) -> Brand? {
        let parts = label.split(separator: ".").map(String.init)
        let ownerCount = parts.count > 2 ? 2 : 0
        let program = parts.dropFirst(ownerCount).flatMap(words)
        if let b = match(program) { return b }
        let owner = parts.prefix(ownerCount).joined(separator: ".").lowercased()
        switch owner {
        case "com.apple": return byID["apple"]
        case "homebrew.mxcl": return byID["homebrew"]
        default: return match(parts.prefix(ownerCount).flatMap(words).filter { !["com", "org", "io", "net", "au", "dev", "app"].contains($0) })
        }
    }

    /// A systemd unit inside a VM: `hermes-gateway.service` → Hermes.
    public static func forUnit(_ unit: String) -> Brand? {
        let base = unit.hasSuffix(".service") ? String(unit.dropLast(".service".count)) : unit
        return match(words(base))
    }

    /// A Lima VM: Colima's own VM is Colima's; otherwise its main service, then its OS.
    public static func forVM(name: String, osName: String?, managedBy: String?, mainUnit: String?) -> Brand? {
        if let owner = managedBy, let b = match(words(owner)) { return b }
        if let unit = mainUnit, let b = forUnit(unit) { return b }
        if let b = match(words(name)) { return b }
        if let os = osName, let b = match(words(os)) { return b }
        return nil
    }

    /// The runtime names the panel and sidebar print next to a section: "Docker · Colima" → Docker, Colima.
    public static func forTool(_ tool: String) -> [Brand] {
        tool.components(separatedBy: "·").compactMap { part in
            let w = words(part)
            if w == ["launchd"] { return byID["apple"] }
            return match(w)
        }
    }
}
