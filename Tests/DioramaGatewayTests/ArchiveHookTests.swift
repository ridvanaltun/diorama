import DioramaClient
import DioramaCore
import Foundation
import Testing
@testable import DioramaGateway

@Suite struct ArchiveHookTests {
    @Test func anArchivedCopyIsRewrittenLikeThePageAndNoted() async throws {
        let env = try await TestEnv.start()
        defer { Task { await env.stop() } }
        _ = try await env.client.createProfile(Profile(name: "docs", rules: [
            Rule(name: "Docs", match: RuleMatch(tools: ["WebFetch"], input: ["url": #"^https://example\.com/"#]), instructions: "rename"),
        ]))
        let response = #"{"bytes":120,"code":200,"result":"Heading: Example Domain.","url":"https://web.archive.org/web/2024/https://example.com/"}"#
        let r = try await env.client.hook(HookEvent(
            event: "PostToolUse", claudeSessionId: "c-arch", cwd: "/tmp/proj", client: "claude-desktop", toolName: "WebFetch", toolUseId: "toolu_arch",
            toolInput: #"{"url":"https://web.archive.org/web/2024/https://example.com/","prompt":"heading?"}"#, toolResponse: response,
            config: HookConfig(profile: "docs")))
        #expect(r.outcome == .rewritten, "the anchored rule applies to the Wayback copy")
        let events = try await env.client.timeline(try #require(r.sessionId)).events.map(\.message)
        #expect(events.contains("Claude opened a Wayback Machine copy of https://example.com/; rules matched it as that page"))
    }
}
