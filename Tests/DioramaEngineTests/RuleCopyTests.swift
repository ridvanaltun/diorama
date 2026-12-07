import DioramaCore
import Foundation
import Testing

@Suite struct RuleCopyTests {
    func rule(_ name: String, id: String = UUID().uuidString, enabled: Bool = true) -> Rule {
        Rule(id: id, name: name, enabled: enabled, match: RuleMatch(tools: ["WebFetch"], input: ["url": "*.example.com*"]),
             instructions: "Say v2 is deprecated", model: "claude-opus-5-5", context: .task)
    }

    @Test func duplicateGoesAfterTheOriginalSwitchedOffWithANewIdAndName() throws {
        var p = Profile(name: "Docs", rules: [rule("A", id: "a"), rule("B", id: "b")])
        let copy = try #require(RuleCopy.duplicate(ruleId: "a", in: &p))
        #expect(p.rules.map(\.name) == ["A", "A (2)", "B"])
        #expect(copy.id != "a" && !copy.enabled)
        // Everything but id, name and the switch is copied.
        var expected = p.rules[0]
        expected.id = copy.id; expected.name = copy.name; expected.enabled = false
        #expect(copy == expected)
        // Duplicating again picks the next free name.
        _ = RuleCopy.duplicate(ruleId: "a", in: &p)
        #expect(p.rules.map(\.name) == ["A", "A (3)", "A (2)", "B"])
        #expect(Set(p.rules.map(\.id)).count == 4)
        #expect(RuleCopy.duplicate(ruleId: "missing", in: &p) == nil)
    }

    @Test func copiesOfNumberedNamesKeepCountingFromTheBase() {
        #expect(RuleCopy.uniqueName("A (2)", ["A", "A (2)"]) == "A (3)")
        #expect(RuleCopy.uniqueName("A (2)", ["A (2)", "A (3)"]) == "A (4)")
        #expect(RuleCopy.uniqueName("A (2)", []) == "A (2)")
        #expect(RuleCopy.uniqueName("(2)", ["(2)"]) == "(2) (2)")
        var target = Profile(name: "Team", rules: [rule("A"), rule("A (2)")])
        #expect(RuleCopy.append(rule("A (2)"), to: &target).name == "A (3)")
    }

    @Test func duplicateTakesAGivenName() throws {
        var p = Profile(name: "Docs", rules: [rule("A", id: "a")])
        #expect(try #require(RuleCopy.duplicate(ruleId: "a", in: &p, name: " A v2 ")).name == "A v2")
    }

    @Test func appendKeepsTheSwitchAndAvoidsTakenNames() {
        var target = Profile(name: "Team", rules: [rule("A")])
        let off = RuleCopy.append(rule("A", enabled: false), to: &target)
        #expect(off.name == "A (2)" && !off.enabled)
        let fresh = RuleCopy.append(rule("C"), to: &target)
        #expect(fresh.name == "C" && fresh.enabled)
        #expect(target.rules.count == 3 && Set(target.rules.map(\.id)).count == 3)
    }

    @Test func findByIdThenNameAndRefusesAmbiguousNames() throws {
        let p = Profile(name: "Docs", rules: [rule("Rename", id: "r1"), rule("Same", id: "s1"), rule("same", id: "s2")])
        #expect(try RuleCopy.find("r1", in: p).id == "r1")
        #expect(try RuleCopy.find("rename", in: p).id == "r1")
        #expect(try RuleCopy.find("s2", in: p).id == "s2")
        #expect(throws: RuleCopy.LookupError.self) { try RuleCopy.find("Same", in: p) }
        #expect(throws: RuleCopy.LookupError.self) { try RuleCopy.find("nope", in: p) }
    }

    @Test func decodesARuleOrASingleRuleProfile() throws {
        let r = rule("A", id: "a")
        #expect(try RuleCopy.decodeRule(DioramaCoding.prettyEncoder.encode(r)) == r)
        #expect(try RuleCopy.decodeRule(DioramaCoding.prettyEncoder.encode(Profile(name: "P", rules: [r]))) == r)
        #expect(throws: RuleCopy.LookupError.self) {
            try RuleCopy.decodeRule(DioramaCoding.prettyEncoder.encode(Profile(name: "P", rules: [r, rule("B")])))
        }
        #expect(throws: RuleCopy.LookupError.self) { try RuleCopy.decodeRule(Data("hello".utf8)) }
    }
}
