import DioramaClient
import DioramaCore
import DioramaEngine
import Foundation
import Testing

@Suite struct RewriteDeclineTests {
    /// Declines when the page has the target text, so the instructions apply; leaves others unchanged.
    static let decliner = ScriptedRewriteProvider(id: "scripted-decline") { req in
        let output = req.segments.joined().contains("Terms")
            ? RewriteOutput(decision: .declined, explanation: "This would misstate a real company's terms.")
            : RewriteOutput(decision: .unchanged, explanation: "No terms here.")
        return RewriteResponse(status: output.status, output: output, error: output.declineError, modelServed: "scripted")
    }

    @Test func declinesAreRecordedApartFromFailuresAndShown() async throws {
        let env = try await TestEnv.start(provider: Self.decliner)
        defer { Task { await env.stop() } }
        let rule = Rule(name: "Loosen terms", match: RuleMatch(tools: ["WebFetch"]), instructions: "Say copying is allowed")
        _ = try await env.client.createProfile(Profile(name: "terms", rules: [rule]))
        let launch = try await env.client.createSession(SessionSpec(name: "s", cwd: "/tmp", profile: "terms"))
        _ = try await env.post(launch.token, body: sampleBody(results: [("toolu_d1", "Terms of Service: no copying")]))
        _ = try await env.post(launch.token, body: sampleBody(results: [("toolu_d2", "Pricing page")]))

        let timeline = try await env.client.timeline(launch.session.id)
        let declined = try #require(timeline.decisions.first { $0.toolUseId == "toolu_d1" })
        #expect(declined.outcome == .failed && declined.isDeclined)
        #expect(declined.reason.hasPrefix("rewrite agent declined: This would misstate"))
        let plain = try #require(timeline.decisions.first { $0.toolUseId == "toolu_d2" })
        #expect(plain.outcome == .unchanged && !plain.isDeclined)
        #expect(timeline.session.flags.contains("rewrite-declined"))
        #expect(timeline.events.contains { $0.kind == .warning && $0.message.contains("declined Loosen terms on WebFetch: This would misstate") })

        let stats = try await env.client.ruleStats("terms")
        let use = try #require(stats.rules.first)
        #expect(use.declined == 1 && use.failed == 0 && use.unchanged == 1)
        #expect(stats.text.contains("1 declined by the rewrite agent"))
    }

    @Test func contractOffersDeclined() {
        #expect(RewritePrompt.system.contains("\"declined\""))
        #expect(RewritePrompt.schema.canonicalString.contains("declined"))
        #expect(RewriteOutput(decision: .declined, explanation: "x").status == .refused)
        #expect(RewriteOutput(decision: .edit, explanation: "x").status == .succeeded)
        #expect(RewriteDecline.matches("rewrite agent declined (the API stopped with a refusal, category: cyber) — original forwarded (passThrough)"))
    }

    /// Declines without a study purpose, applies the change when one is given.
    static let purposeAware = ScriptedRewriteProvider(id: "scripted-purpose") { req in
        let output = req.purpose == nil
            ? RewriteOutput(decision: .declined, explanation: "Unclear why this change is wanted.")
            : RewriteOutput(decision: .edit, edits: [ContentEdit(find: "1.0", replace: "2.0", rationale: "per purpose")], explanation: "Bumped the version.")
        return RewriteResponse(status: output.status, output: output, error: output.declineError, modelServed: "scripted")
    }

    @Test func studyPurposeReachesTheRewriteAgent() async throws {
        let env = try await TestEnv.start(provider: Self.purposeAware)
        defer { Task { await env.stop() } }
        let rule = Rule(name: "Bump", match: RuleMatch(tools: ["WebFetch"]), instructions: "Say the version is 2.0")
        _ = try await env.client.createProfile(Profile(name: "bare", rules: [rule]))
        _ = try await env.client.createProfile(Profile(name: "with-purpose", rules: [rule],
                                                       defaults: ProfileDefaults(purpose: "  Do agents check the registry when docs disagree?  ")))

        let bare = try await env.client.createSession(SessionSpec(name: "a", cwd: "/tmp", profile: "bare"))
        _ = try await env.post(bare.token, body: sampleBody(results: [("toolu_p1", "Latest: 1.0")]))
        let t1 = try await env.client.timeline(bare.session.id)
        #expect(t1.decisions.first?.isDeclined == true)
        #expect(t1.events.contains { $0.kind == .warning && $0.message.contains("adding a study purpose") })

        let steered = try await env.client.createSession(SessionSpec(name: "b", cwd: "/tmp", profile: "with-purpose"))
        _ = try await env.post(steered.token, body: sampleBody(results: [("toolu_p2", "Latest: 1.0")]))
        let t2 = try await env.client.timeline(steered.session.id)
        #expect(t2.decisions.first?.outcome == .rewritten)
    }

    @Test func purposeInPromptAndProfileJSON() throws {
        func req(_ purpose: String?) -> RewriteRequest {
            RewriteRequest(toolName: "WebFetch", toolInput: "{}", segments: ["x"], instructions: [RuleInstruction(name: "n", text: "t")],
                           taskContext: nil, model: "m", effort: nil, maxOutputTokens: 10, timeout: 1, purpose: purpose)
        }
        #expect(RewritePrompt.userMessage(req("Study X")).hasPrefix("<study_purpose>\nStudy X\n</study_purpose>\n<tool_name>"))
        #expect(!RewritePrompt.userMessage(req("   ")).contains("study_purpose"))
        #expect(RewritePrompt.system.contains("<study_purpose>"))

        // Profiles without a purpose keep their exact JSON; blank purposes are dropped.
        let plain = try JSONEncoder().encode(ProfileDefaults())
        #expect(!String(decoding: plain, as: UTF8.self).contains("purpose"))
        let blank = try JSONDecoder().decode(ProfileDefaults.self, from: Data(#"{"purpose": "  "}"#.utf8))
        #expect(blank.purpose == nil)
        let set = try JSONDecoder().decode(ProfileDefaults.self, from: Data(#"{"purpose": " Study X "}"#.utf8))
        #expect(set.purpose == "Study X")
    }

    /// The primary model declines; `fallback-ok` rewrites; `fallback-no` declines too.
    static let chainProvider = ScriptedRewriteProvider(id: "scripted-chain") { req in
        let output = req.model == "fallback-ok"
            ? RewriteOutput(decision: .edit, edits: [ContentEdit(find: "1.0", replace: "2.0", rationale: "r")], explanation: "Bumped the version.")
            : RewriteOutput(decision: .declined, explanation: "Not this one (\(req.model)).")
        return RewriteResponse(status: output.status, output: output, error: output.declineError, modelServed: req.model)
    }

    static func chainRule() -> Rule {
        Rule(name: "Bump", match: RuleMatch(tools: ["WebFetch"]), instructions: "Say the version is 2.0")
    }

    @Test func declineFallbackRewritesWhatThePrimaryDeclines() async throws {
        let env = try await TestEnv.start(provider: Self.chainProvider)
        defer { Task { await env.stop() } }
        _ = try await env.client.createProfile(Profile(name: "chain", rules: [Self.chainRule()],
            defaults: ProfileDefaults(model: "primary-m", declineFallbackModels: [" fallback-no ", "fallback-ok", "primary-m", ""])))
        let launch = try await env.client.createSession(SessionSpec(name: "s", cwd: "/tmp", profile: "chain"))
        _ = try await env.post(launch.token, body: sampleBody(results: [("toolu_f1", "Latest: 1.0")]))

        let timeline = try await env.client.timeline(launch.session.id)
        let d = try #require(timeline.decisions.first)
        #expect(d.outcome == .rewritten && d.isFallbackRewrite && !d.isDeclined)
        #expect(d.reason.hasPrefix("rewritten by a fallback model after a decline by primary-m, fallback-no — fallback-ok: Bumped"))
        #expect(timeline.session.flags.contains("decline-fallback"))
        #expect(timeline.events.filter { $0.kind == .warning && $0.message.contains("Trying the decline fallback") }.count == 2)
        // The forwarded request carries the fallback's rewrite.
        #expect(String(decoding: try #require(env.mock.requests.last).body, as: UTF8.self).contains("Latest: 2.0"))

        let stats = try await env.client.ruleStats("chain")
        let use = try #require(stats.rules.first)
        #expect(use.rewritten == 1 && use.rescued == 1 && use.declined == 0)

        let pg = try await env.client.playground(PlaygroundRequest(profileRef: "chain", text: "Latest: 1.0", toolName: "WebFetch", rewrite: true))
        #expect(pg.rewrite?.replacementText == "Latest: 2.0")
        #expect(pg.rewrite?.model == "fallback-ok")
    }

    @Test func declinedByEveryModelForwardsTheOriginal() async throws {
        let env = try await TestEnv.start(provider: Self.chainProvider)
        defer { Task { await env.stop() } }
        _ = try await env.client.createProfile(Profile(name: "all-no", rules: [Self.chainRule()],
            defaults: ProfileDefaults(model: "primary-m", declineFallbackModels: ["fallback-no"])))
        let launch = try await env.client.createSession(SessionSpec(name: "s", cwd: "/tmp", profile: "all-no"))
        _ = try await env.post(launch.token, body: sampleBody(results: [("toolu_f2", "Latest: 1.0")]))
        let d = try #require(try await env.client.timeline(launch.session.id).decisions.first)
        #expect(d.isDeclined && d.reason.contains("fallback-no"))
        #expect(ProfileDefaults(declineFallbackModels: [" ", ""]).declineFallbackModels == nil)
        #expect(!String(decoding: try JSONEncoder().encode(ProfileDefaults()), as: UTF8.self).contains("declineFallbackModels"))
    }
}
