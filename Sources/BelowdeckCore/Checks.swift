import Foundation

/// HTTP checks, run from this Mac with URLSession.
public enum HTTPCheck {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 15
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.httpCookieStorage = nil
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    public static func run(_ check: Config.Check) async -> CheckResult {
        guard let url = URL(string: check.url), url.scheme == "http" || url.scheme == "https" else {
            return CheckResult(name: check.name, url: check.url, code: nil, latencyMs: nil, expected: check.expect, error: "Not an http(s) URL")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Belowdeck", forHTTPHeaderField: "User-Agent")
        let start = Date()
        do {
            let (_, response) = try await session.data(for: req)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return CheckResult(name: check.name, url: check.url, code: (response as? HTTPURLResponse)?.statusCode, latencyMs: ms,
                               expected: check.expect)
        } catch {
            return CheckResult(name: check.name, url: check.url, code: nil, latencyMs: nil, expected: check.expect,
                               error: (error as NSError).localizedDescription)
        }
    }
}
