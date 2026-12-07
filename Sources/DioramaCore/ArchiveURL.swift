import Foundation

/// Web archives, caches and reader proxies that show another page: the Wayback Machine,
/// archive.today, Google's cache, Google Translate's page proxy, r.jina.ai and 12ft.io. Rules
/// match such an address as the page it shows, so Claude can't read around a rewrite by opening
/// an archived copy, and the timeline notes the visit.
public enum ArchiveURL {
    public struct Unwrapped: Sendable, Hashable {
        /// The service, for messages: "Wayback Machine".
        public var service: String
        /// The page it shows, with a scheme: "https://example.com/docs".
        public var original: String
    }

    /// The page an archive, cache or proxy address shows. Nil for other addresses, and for
    /// archive addresses that don't name the page (an archive.today short id).
    public static func unwrap(_ address: String) -> Unwrapped? {
        var s = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let url = URLComponents(string: s), let host = url.host?.lowercased() else { return nil }
        let path = url.percentEncodedPath
        let pathAndQuery = path + (url.percentEncodedQuery.map { "?" + $0 } ?? "")
        func query(_ name: String) -> String? { url.queryItems?.first { $0.name == name }?.value }

        switch host {
        case "web.archive.org", "archive.org", "www.archive.org", "wayback.archive.org":
            // /web/20240101000000/https://example.com/x, /web/2024*/example.com, /web/20240101id_/…
            if let r = pathAndQuery.range(of: #"^/web/[^/]*/"#, options: .regularExpression) {
                return make("Wayback Machine", String(pathAndQuery[r.upperBound...]))
            }
            // The availability API: /wayback/available?url=example.com
            if path.hasPrefix("/wayback/available"), let u = query("url") { return make("Wayback Machine", u) }
            return nil
        case "archive.ph", "archive.is", "archive.today", "archive.li", "archive.vn", "archive.md", "archive.fo",
             "www.archive.ph", "www.archive.is", "www.archive.today":
            if let u = query("url") { return make("archive.today", u) }
            // /newest/https://…, /oldest/…, /2024.01.01-000000/https://…, /o/AbCd/https://…, or /https://… itself.
            if let r = pathAndQuery.range(of: #"https?:/{1,2}.+$"#, options: .regularExpression) {
                return make("archive.today", String(pathAndQuery[r]))
            }
            if let r = pathAndQuery.range(of: #"^/(newest|oldest|timegate|timemap/link|[0-9]{4}\.[0-9.]+-[0-9]+)/"#, options: .regularExpression) {
                return make("archive.today", String(pathAndQuery[r.upperBound...]))
            }
            return nil
        case "webcache.googleusercontent.com":
            // /search?q=cache:example.com/x or q=cache:AbCdEf123:example.com/x
            // In a query "+" is a space: "cache:example.com/x+more words".
            guard var q = query("q")?.replacingOccurrences(of: "+", with: " "), q.hasPrefix("cache:") else { return nil }
            q.removeFirst("cache:".count)
            if let r = q.range(of: #"^[A-Za-z0-9_-]{8,}:(?!//)"#, options: .regularExpression) { q.removeSubrange(r) }
            return make("Google cache", q.split(separator: " ").first.map(String.init) ?? q)
        case "r.jina.ai":
            return make("r.jina.ai", String(pathAndQuery.dropFirst()))
        case "12ft.io", "www.12ft.io":
            if let u = query("q") { return make("12ft.io", u) }
            return make("12ft.io", String(pathAndQuery.dropFirst()))
        default:
            // Google Translate's proxy: docs-example-com.translate.goog/x?_x_tr_sl=… shows docs.example.com/x
            // ("-" stands for ".", "--" for "-").
            guard host.hasSuffix(".translate.goog") else { return nil }
            let encoded = String(host.dropLast(".translate.goog".count))
            let original = encoded.replacingOccurrences(of: "--", with: "\u{0}").replacingOccurrences(of: "-", with: ".")
                .replacingOccurrences(of: "\u{0}", with: "-")
            var rest = URLComponents()
            rest.percentEncodedPath = path
            rest.queryItems = url.queryItems?.filter { !$0.name.hasPrefix("_x_tr_") }
            if rest.queryItems?.isEmpty == true { rest.queryItems = nil }
            return make("Google Translate", "https://" + original + (rest.string ?? ""))
        }
    }

    private static func make(_ service: String, _ target: String) -> Unwrapped? {
        var t = target.removingPercentEncoding ?? target
        t = t.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        // "https:/example.com" (a collapsed double slash in a path) and addresses without a scheme.
        if let r = t.range(of: #"^https?:/(?!/)"#, options: .regularExpression) { t.replaceSubrange(r, with: t[r].dropLast() + "//") }
        if !t.lowercased().hasPrefix("http://"), !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard let host = URLComponents(string: t)?.host, host.contains(".") else { return nil }
        // An archive of an archive: show the innermost page.
        if let inner = unwrap(t) { return Unwrapped(service: service, original: inner.original) }
        return Unwrapped(service: service, original: t)
    }
}
