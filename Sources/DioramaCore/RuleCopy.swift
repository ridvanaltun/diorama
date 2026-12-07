import Foundation

/// Copying rules within a profile and between profiles. A copy is a new rule: it gets a new id,
/// so it never shares usage counts, session switches or audit history with the rule it came from.
public enum RuleCopy {
    /// `name`, or `name (2)`, `name (3)`, … when the name is taken. A name that already ends in a
    /// number keeps counting from its base: a copy of "A (2)" is "A (3)", not "A (2) (2)".
    public static func uniqueName(_ name: String, _ taken: Set<String>) -> String {
        guard taken.contains(name) else { return name }
        var base = name
        if let r = name.range(of: #" \(\d+\)$"#, options: .regularExpression), r.lowerBound > name.startIndex {
            base = String(name[..<r.lowerBound])
        }
        var n = 2
        while taken.contains("\(base) (\(n))") { n += 1 }
        return "\(base) (\(n))"
    }

    /// `rule` as a new rule for `target`: a fresh id, and a name no rule in `target` has.
    public static func copy(_ rule: Rule, into target: Profile, name: String? = nil) -> Rule {
        var copy = rule
        copy.id = UUID().uuidString.lowercased()
        let base = (name ?? rule.name).trimmingCharacters(in: .whitespaces)
        copy.name = uniqueName(base.isEmpty ? "Untitled rule" : base, Set(target.rules.map(\.name)))
        return copy
    }

    /// Duplicates a rule of `profile` in place: the copy goes right after it and starts switched
    /// off, so the profile behaves as before until the copy is edited and switched on (two
    /// matching rules would otherwise both send their instructions). Nil if no rule has that id.
    public static func duplicate(ruleId: String, in profile: inout Profile, name: String? = nil) -> Rule? {
        guard let i = profile.rules.firstIndex(where: { $0.id == ruleId }) else { return nil }
        var copy = copy(profile.rules[i], into: profile, name: name)
        copy.enabled = false
        profile.rules.insert(copy, at: i + 1)
        return copy
    }

    /// Appends a copy of `rule` to `target`, keeping whether it's switched on.
    @discardableResult
    public static func append(_ rule: Rule, to target: inout Profile, name: String? = nil) -> Rule {
        let copy = copy(rule, into: target, name: name)
        target.rules.append(copy)
        return copy
    }

    /// The id a session's prompt has among its rules (as in `diorama session rule … session-prompt`).
    public static let sessionPromptId = "session-prompt"

    /// The rules a session ran with: its profile version's rules, in order, then its session prompt
    /// as a rule named after the session ("Session prompt (fix docs)"), so a copy says where it came from.
    public static func sessionRules(profileVersion: Profile?, prompt: SessionPrompt?, sessionName: String) -> [Rule] {
        var rules = profileVersion?.rules ?? []
        if let prompt {
            var r = prompt.asRule(id: sessionPromptId)
            let name = sessionName.trimmingCharacters(in: .whitespaces)
            r.name = name.isEmpty ? "Session prompt" : "Session prompt (\(name))"
            rules.append(r)
        }
        return rules
    }

    /// The rule named by id, or else by name (case-insensitive). Throws when nothing or more than one rule matches.
    public static func find(_ idOrName: String, in profile: Profile) throws -> Rule {
        if let r = profile.rules.first(where: { $0.id == idOrName }) { return r }
        let byName = profile.rules.filter { $0.name.caseInsensitiveCompare(idOrName) == .orderedSame }
        guard !byName.isEmpty else { throw LookupError(description: "“\(profile.name)” has no rule named or with id “\(idOrName)”.") }
        guard byName.count == 1 else {
            throw LookupError(description: "“\(profile.name)” has \(byName.count) rules named “\(idOrName)”; use its id: " + byName.map(\.id).joined(separator: ", "))
        }
        return byName[0]
    }

    /// A rule from pasted or file JSON: a rule object, or a profile whose only rule it is.
    public static func decodeRule(_ data: Data) throws -> Rule {
        if let r = try? DioramaCoding.decoder.decode(Rule.self, from: data) { return r }
        if let p = try? DioramaCoding.decoder.decode(Profile.self, from: data), p.rules.count == 1 { return p.rules[0] }
        throw LookupError(description: "This isn't a Diorama rule (expected JSON with a name and match, as Copy as JSON writes).")
    }

    public struct LookupError: Error, CustomStringConvertible, LocalizedError {
        public let description: String
        public var errorDescription: String? { description }
    }
}
