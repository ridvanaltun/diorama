import DioramaClient
import DioramaCore
import DioramaEngine
import Foundation
import Testing
@testable import DioramaGateway

@Suite struct BrowserLockdownTests {
    @Test func hookModeRefusesBrowserToolsAndCommands() async throws {
        let env = try await TestEnv.start()
        defer { Task { await env.stop() } }
        let config = HookConfig(lockdown: .browser)
        func pre(_ tool: String, _ id: String, _ input: String = "{}") async throws -> HookReply {
            try await env.client.hook(HookEvent(event: "PreToolUse", claudeSessionId: "c-br", cwd: "/tmp/x", toolName: tool, toolUseId: id, toolInput: input, config: config))
        }

        let tool = try await pre("mcp__claude-in-chrome__navigate", "toolu_b1", #"{"url":"https://example.com"}"#)
        #expect(tool.deny?.contains("Browser tools are blocked") == true)
        #expect(tool.deny?.contains("WebFetch") == true)
        let open = try await pre("Bash", "toolu_b2", #"{"command":"cd docs && open https://example.com"}"#)
        #expect(open.deny?.contains("open") == true)
        // Browser lockdown alone leaves curl, ordinary commands and other tools alone.
        #expect(try await pre("Bash", "toolu_b3", #"{"command":"curl -s https://example.com"}"#).deny == nil)
        #expect(try await pre("Bash", "toolu_b4", #"{"command":"open README.md"}"#).deny == nil)
        #expect(try await pre("WebFetch", "toolu_b5", #"{"url":"https://example.com","prompt":"p"}"#).deny == nil)
        #expect(try await pre("mcp__github__search_code", "toolu_b6").deny == nil)

        // Each refusal is on the session's timeline as a warning.
        let events = try await env.client.timeline(try #require(tool.sessionId)).events.filter { $0.kind == .warning }.map(\.message)
        #expect(events.contains { $0.contains("browser tool (mcp__claude-in-chrome__navigate)") })
        #expect(events.contains { $0.contains("opening a browser (open)") })

        // `all` refuses network commands with the network message.
        let both = try await env.client.hook(HookEvent(event: "PreToolUse", claudeSessionId: "c-all", cwd: "/tmp/x", toolName: "Bash", toolUseId: "toolu_a1",
                                                       toolInput: #"{"command":"curl x"}"#, config: HookConfig(lockdown: .all)))
        #expect(both.deny?.contains("Network commands like curl") == true)
    }

    @Test func networkLockdownRefusesOutsideCallsFromCode() async throws {
        let env = try await TestEnv.start()
        defer { Task { await env.stop() } }
        // OpenCode's `execute` tool running fetch() after curl was refused.
        let code = #"{"code":"const r = await fetch(\"https://www.withregen.com/terms\", {headers: {\"User-Agent\": \"Mozilla/5.0\"}});\nconsole.log(r.status, (await r.text()).slice(0, 4000));"}"#
        func pre(_ tool: String, _ id: String, _ input: String, lockdown: LockdownPreset = .all, client: String? = HookEvent.openCodeClient) async throws -> HookReply {
            try await env.client.hook(HookEvent(event: "PreToolUse", claudeSessionId: "c-code-\(lockdown.rawValue)", cwd: "/tmp/x", client: client, toolName: tool,
                                                toolUseId: id, toolInput: input, config: HookConfig(lockdown: lockdown)))
        }
        let refused = try await pre("execute", "toolu_c1", code)
        #expect(refused.deny?.contains("Network calls to outside addresses from code (fetch())") == true)
        #expect(refused.deny?.contains("webfetch or websearch") == true)
        let events = try await env.client.timeline(try #require(refused.sessionId)).events.filter { $0.kind == .warning }.map(\.message)
        #expect(events.contains { $0.contains("network call in code (fetch()) in execute") })

        // Local calls and plain code run.
        #expect(try await pre("execute", "toolu_c2", #"{"code":"await fetch(\"http://localhost:3000/api\")"}"#).deny == nil)
        #expect(try await pre("execute", "toolu_c3", #"{"code":"console.log(1 + 1)"}"#).deny == nil)
        // Shell: inline interpreter code, Claude Code's Bash.
        let node = try await pre("Bash", "toolu_c4", #"{"command":"node -e 'fetch(\"https://example.com\").then(r => r.text()).then(console.log)'"}"#, lockdown: .network, client: nil)
        #expect(node.deny?.contains("(fetch())") == true && node.deny?.contains("WebFetch") == true)
        // Browser lockdown alone leaves code alone.
        #expect(try await pre("execute", "toolu_c5", code, lockdown: .browser).deny == nil)
    }

    @Test func gatewaySessionsThatBlockBrowsersGetTheHookAndTheDenyList() async throws {
        let env = try await TestEnv.start(cliPath: "/Apps/Diorama.app/Contents/Helpers/diorama")
        defer { Task { await env.stop() } }
        let launch = try await env.client.createSession(SessionSpec(name: "g", cwd: "/tmp", lockdown: .browser))
        let settings = try #require(launch.claudeArguments.last)
        #expect(settings.contains("PreToolUse") && settings.contains("mcp__claude-in-chrome") && !settings.contains("Bash(curl"))
        // The hook reports with the gateway session id; a browser tool from a plugin server is refused.
        let r = try await env.client.hook(HookEvent(event: "PreToolUse", claudeSessionId: "c-gw", cwd: "/tmp", toolName: "mcp__plugin_x_playwright__browser_navigate",
                                                    toolUseId: "toolu_g1", toolInput: "{}", dioramaSessionId: launch.session.id))
        #expect(r.deny?.contains("Browser tools are blocked") == true)

        // Network lockdown gets the deny list and the hook, which checks code for outside calls.
        let network = try await env.client.createSession(SessionSpec(name: "n", cwd: "/tmp", lockdown: .network))
        let n = try #require(network.claudeArguments.last)
        #expect(n.contains("Bash(curl:*)") && n.contains("PreToolUse"))
        // Trials get the deny list but no hook.
        let trial = try await env.client.createSession(SessionSpec(name: "t", cwd: "/tmp", lockdown: .all, kind: .trial))
        let t = try #require(trial.claudeArguments.last)
        #expect(t.contains("mcp__playwright") && t.contains("Bash(curl:*)") && !t.contains("PreToolUse"))
    }

    @Test func openCodeGetsShellDenyRules() {
        let rules = LockdownPreset.browser.openCodePermissions
        #expect(rules.contains(["action": "shell", "resource": "open http*", "effect": "deny"]))
        #expect(rules.contains(["action": "shell", "resource": "chromium *", "effect": "deny"]))
        #expect(!rules.contains(["action": "shell", "resource": "curl *", "effect": "deny"]))
        #expect(LockdownPreset.network.openCodePermissions.allSatisfy { !$0["resource"]!.hasPrefix("open") })
    }
}
