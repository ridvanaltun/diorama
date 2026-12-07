import DioramaCore
import DioramaEngine
import DioramaJSON
import Foundation
import Testing

@Suite struct ArchiveURLTests {
    @Test func unwrapsArchivesCachesAndProxies() {
        let cases: [(String, String, String)] = [
            ("https://web.archive.org/web/20240101000000/https://example.com/docs?v=2", "Wayback Machine", "https://example.com/docs?v=2"),
            ("web.archive.org/web/2024*/example.com/docs", "Wayback Machine", "https://example.com/docs"),
            ("https://web.archive.org/web/20240101id_/http://example.com/", "Wayback Machine", "http://example.com/"),
            ("https://web.archive.org/web/2024/https:/example.com/x", "Wayback Machine", "https://example.com/x"),
            ("https://archive.org/wayback/available?url=example.com/docs", "Wayback Machine", "https://example.com/docs"),
            ("https://archive.ph/newest/https://example.com/docs", "archive.today", "https://example.com/docs"),
            ("https://archive.is/2024.01.01-120000/https://example.com/", "archive.today", "https://example.com/"),
            ("https://archive.today/?run=1&url=https%3A%2F%2Fexample.com%2Fdocs", "archive.today", "https://example.com/docs"),
            ("https://archive.ph/o/AbCd1/https://example.com/x", "archive.today", "https://example.com/x"),
            ("https://webcache.googleusercontent.com/search?q=cache:example.com/docs", "Google cache", "https://example.com/docs"),
            ("https://webcache.googleusercontent.com/search?q=cache:AbCdEf123456:https://example.com/docs+v2", "Google cache", "https://example.com/docs"),
            ("https://r.jina.ai/https://example.com/docs", "r.jina.ai", "https://example.com/docs"),
            ("https://12ft.io/proxy?q=https%3A%2F%2Fexample.com%2Fa", "12ft.io", "https://example.com/a"),
            ("https://12ft.io/https://example.com/a", "12ft.io", "https://example.com/a"),
            ("https://docs-example-com.translate.goog/guide?_x_tr_sl=auto&_x_tr_tl=tr&page=2", "Google Translate", "https://docs.example.com/guide?page=2"),
            ("https://my--site-example-com.translate.goog/", "Google Translate", "https://my-site.example.com/"),
            // An archive of an archive shows the innermost page.
            ("https://archive.ph/newest/https://web.archive.org/web/2024/https://example.com/z", "archive.today", "https://example.com/z"),
        ]
        for (address, service, original) in cases {
            let u = ArchiveURL.unwrap(address)
            #expect(u?.service == service, "\(address)")
            #expect(u?.original == original, "\(address) → \(u?.original ?? "nil")")
        }
        for address in ["https://example.com/web/2024/https://other.com", "https://archive.org/details/somebook", "https://archive.ph/AbCd1",
                        "https://web.archive.org/", "https://www.google.com/search?q=cache:x", "not a url", "https://r.jina.ai/"] {
            #expect(ArchiveURL.unwrap(address) == nil, "\(address)")
        }
    }

    @Test func rulesMatchAnArchivedCopyAsThePageItShows() throws {
        let rule = Rule(name: "Docs", match: RuleMatch(tools: ["WebFetch"], input: ["url": #"^https://example\.com/docs"#]), instructions: "x")
        func ctx(_ url: String) throws -> MatchContext {
            MatchContext(toolName: "WebFetch", toolInput: try JSONValue.parse(#"{"url":"\#(url)","prompt":"p"}"#), text: "page", requestClass: "main", isError: false)
        }
        #expect(RuleMatcher.matches(rule, try ctx("https://example.com/docs/v2")))
        #expect(RuleMatcher.matches(rule, try ctx("https://web.archive.org/web/2024/https://example.com/docs/v2")))
        #expect(RuleMatcher.matches(rule, try ctx("https://r.jina.ai/https://example.com/docs")))
        #expect(!RuleMatcher.matches(rule, try ctx("https://web.archive.org/web/2024/https://other.com/docs")))
        #expect(!RuleMatcher.matches(rule, try ctx("https://other.com/docs")))
        // The mismatch reason names both addresses.
        let why = try #require(RuleMatcher.mismatch(rule, try ctx("https://web.archive.org/web/2024/https://other.com/docs")))
        #expect(why.contains("other.com/docs") && why.contains("Wayback Machine"))
    }
}
