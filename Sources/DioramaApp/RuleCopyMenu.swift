import DioramaClient
import DioramaCore
import SwiftUI

extension AppModel {
    /// Saves a new version of `target` with a copy of `rule`; returns a line saying what happened.
    func copyRule(_ rule: Rule, to target: ProfileSummary) async -> String? {
        guard let d = await perform({ try await $0.profile(target.id) }) else { return nil }
        var p = d.current.profile
        let copy = RuleCopy.append(rule, to: &p)
        guard let saved = await perform({ try await $0.updateProfile(target.id, p) }) else { return nil }
        await refreshProfiles()
        return "Copied to “\(target.name)” as “\(copy.name)”\(copy.enabled ? "" : ", switched off like the original,") (now v\(saved.current.number))."
            + (saved.syncedFile != nil ? " That profile is synced from a file: a change to the file replaces it." : "")
    }

    func copyRuleAsJSON(_ rule: Rule) -> String {
        if let data = try? DioramaCoding.prettyEncoder.encode(rule) { copyToPasteboard(String(decoding: data, as: UTF8.self)) }
        return "Copied “\(rule.name)” as JSON. Use Paste Rule in any profile."
    }
}

/// "Copy to Profile ▸ …" and "Copy as JSON" for one rule, as menu items.
struct CopyRuleItems: View {
    @Environment(AppModel.self) private var model
    let rule: Rule
    /// A profile not to offer (the one being edited).
    var excluding: String?
    let notice: (String) -> Void

    var body: some View {
        Menu("Copy to Profile") {
            let targets = model.profiles.filter { $0.id != excluding && $0.archived != true }
            if targets.isEmpty { Text("No other profiles") }
            ForEach(targets) { p in
                Button(p.name) { Task { if let n = await model.copyRule(rule, to: p) { notice(n) } } }
            }
        }
        Button("Copy as JSON") { notice(model.copyRuleAsJSON(rule)) }
    }
}

/// A session's rules (its profile version's, then its session prompt), each with copy actions.
struct SessionCopyRuleMenu: View {
    let rules: [Rule]
    let notice: (String) -> Void

    var body: some View {
        Menu {
            Section("Copy a rule this session used") {
                ForEach(rules) { r in
                    Menu(r.name.isEmpty ? "Untitled rule" : r.name) { CopyRuleItems(rule: r, notice: notice) }
                }
            }
            Text("Copies are new rules; this session keeps its own.")
        } label: {
            Label("Copy Rule", systemImage: "doc.on.doc")
        }
        .controlSize(.small).fixedSize()
        .help("Copy a rule or the session prompt this session used into a profile, or as JSON")
    }
}
