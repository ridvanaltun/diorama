import AppKit
import DioramaCore
import SwiftUI
import UniformTypeIdentifiers

struct ProfilesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: String?
    @State private var showTemplates = false
    @State private var showArchived = false
    @State private var archivedProfiles: [ProfileSummary] = []
    @State private var archiving: ArchiveProfileRequest?

    var listed: [ProfileSummary] { showArchived ? archivedProfiles : model.profiles }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
            if showArchived {
                Label("Archived profiles", systemImage: "archivebox").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 4)
            }
            List(listed, selection: $selection) { p in
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.headline)
                    Text("v\(p.currentVersionNumber) · \(Fmt.plural(p.ruleCount, "rule"))").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .tag(p.id)
                .contextMenu {
                    if p.isArchived {
                        Button("Unarchive") { Task { await unarchive(p) } }
                    } else {
                        Button("Archive…") { Task { await askToArchive(p) } }
                    }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                Task { for url in urls where url.pathExtension.lowercased() == "json" { await importProfile(from: url) } }
                return urls.contains { $0.pathExtension.lowercased() == "json" }
            }
            .overlay {
                if showArchived, archivedProfiles.isEmpty {
                    ContentUnavailableView("No archived profiles", systemImage: "archivebox",
                                           description: Text("Archive a profile from its right-click menu to hide it from lists and pickers."))
                } else if !showArchived, model.profiles.isEmpty {
                    ContentUnavailableView {
                        Label("No profiles", systemImage: "slider.horizontal.3")
                    } description: {
                        Text("A profile is a versioned set of rules: which tool results to change, and how.")
                    } actions: {
                        Button("Choose a template") { showTemplates = true }
                    }
                }
            }
            }
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
            Group {
                if let id = selection {
                    ProfileEditor(profileId: id).id(id)
                } else {
                    ContentUnavailableView("Select a profile", systemImage: "slider.horizontal.3",
                                           description: Text("Every save creates a new immutable version, so sessions and experiments stay reproducible."))
                }
            }
            .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItem {
                Button { chooseImport() } label: { Label("Import Profile…", systemImage: "square.and.arrow.down") }
                    .help("Import a profile from a .json file (you can also drop files on the list)")
            }
            ToolbarItem {
                Button { showTemplates = true } label: { Label("New Profile", systemImage: "plus") }
            }
            ToolbarItem {
                Menu {
                    Toggle("Show Archived Profiles", isOn: $showArchived)
                    if let id = selection, let p = model.profiles.first(where: { $0.id == id }), !showArchived {
                        Divider()
                        Button("Archive “\(p.name)”…") { Task { await askToArchive(p) } }
                    }
                } label: { Label("Archive", systemImage: "archivebox") }
                .help("Hide profiles you no longer use (nothing is deleted)")
            }
        }
        .sheet(isPresented: $showTemplates) { NewProfileSheet(selection: $selection) }
        .sheet(item: $archiving) { req in
            ArchiveProfileSheet(request: req, others: model.profiles.filter { $0.id != req.profile.id }) { moveTo in
                Task { await archive(req.profile, moveTo: moveTo) }
            }
        }
        .onChange(of: showArchived) { _, archived in
            if archived || !model.profiles.contains(where: { $0.id == selection }) { selection = nil }
            Task { await refreshArchived() }
        }
        .onChange(of: model.profiles) { _, _ in if showArchived { Task { await refreshArchived() } } }
        .onChange(of: model.wantsNewProfile, initial: true) { _, wants in
            if wants {
                showTemplates = true
                model.wantsNewProfile = false
            }
        }
        .navigationTitle("Profiles")
        .task { if model.snapshotDir != nil, selection == nil { selection = model.profiles.first?.id } }
    }

    func refreshArchived() async {
        archivedProfiles = (try? await model.client?.profiles(archived: "only")) ?? []
    }

    /// Looks up what names the profile first, so the confirmation can say what stops working.
    func askToArchive(_ p: ProfileSummary) async {
        guard let refs = await model.perform({ try await $0.profileReferences(p.id) }) else { return }
        archiving = ArchiveProfileRequest(profile: p, references: refs)
    }

    func archive(_ p: ProfileSummary, moveTo: String? = nil) async {
        if let moveTo, await model.perform({ try await $0.repointProfile(p.id, to: moveTo) }) == nil { return }
        guard await model.perform({ try await $0.archiveProfile(p.id) }) != nil else { return }
        if moveTo != nil { await model.refreshSettings() }
        if selection == p.id { selection = nil }
        await model.refreshProfiles()
    }

    func unarchive(_ p: ProfileSummary) async {
        guard await model.perform({ try await $0.unarchiveProfile(p.id) }) != nil else { return }
        await model.refreshProfiles()
        await refreshArchived()
        showArchived = false
        selection = p.id
    }

    func chooseImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        guard panel.runModal() == .OK else { return }
        Task { for url in panel.urls { await importProfile(from: url) } }
    }

    /// Imports as a new profile (version 1); a taken name gets a number appended.
    func importProfile(from url: URL) async {
        do {
            let data = try Data(contentsOf: url)
            let profile = try FormLogic.importedProfile(data, existingNames: Set(model.profiles.map(\.name)))
            guard let created = await model.perform({ try await $0.createProfile(profile) }) else { return }
            await model.refreshProfiles()
            selection = created.profileId
        } catch {
            model.report(error)
        }
    }
}

struct ArchiveProfileRequest: Identifiable {
    let profile: ProfileSummary
    let references: [ProfileReference]
    var id: String { profile.id }
}

/// Confirms archiving a profile, listing what names it, and offers to move folder defaults,
/// launchers and hooks to another profile first.
struct ArchiveProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    let request: ArchiveProfileRequest
    let others: [ProfileSummary]
    let archive: (_ moveTo: String?) -> Void
    @State private var moveTo: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Archive “\(request.profile.name)”?").font(.title2.bold())
            Text(FormLogic.archiveProfileMessage(request.references, movingTo: moveTo.flatMap { id in others.first { $0.id == id }?.name }))
                .fixedSize(horizontal: false, vertical: true)
            if FormLogic.movableReferences(request.references) > 0, !others.isEmpty {
                Picker("Move folder defaults, launchers and hooks to", selection: $moveTo) {
                    Text("Leave them as they are").tag(String?.none)
                    ForEach(others) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(moveTo == nil ? "Archive" : "Move and Archive", role: .destructive) {
                    archive(moveTo)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

struct NewProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String?
    @State private var templates: [Profile] = []
    @State private var name = ""
    @State private var chosen = -1

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New profile").font(.title2.bold())
            TextField("Name", text: $name)
            Text("Start from").font(.headline)
            List(selection: Binding(get: { chosen }, set: { chosen = $0 ?? -1 })) {
                Text("Empty profile").tag(-1)
                ForEach(Array(templates.enumerated()), id: \.offset) { i, t in
                    VStack(alignment: .leading) {
                        Text(t.name)
                        Text(t.description).font(.caption).foregroundStyle(.secondary)
                    }.tag(i)
                }
            }
            .frame(height: 400)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Create") {
                    Task {
                        var p = chosen >= 0 && chosen < templates.count ? templates[chosen] : Profile(name: "")
                        if !name.isEmpty { p.name = name }
                        if p.name.isEmpty { p.name = "New profile" }
                        if let v = await model.perform({ try await $0.createProfile(p) }) {
                            await model.refreshProfiles()
                            selection = v.profileId
                            dismiss()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .task { templates = await model.perform { try await $0.templates() } ?? [] }
    }
}

/// Edits a working copy of a profile; Save creates a new immutable version.
struct ProfileEditor: View {
    @Environment(AppModel.self) private var model
    let profileId: String
    @State private var detail: ProfileDetail?
    @State private var draft = Profile(name: "")
    @State private var selectedRule: String?
    @State private var showPlayground = false
    @State private var stats: ProfileRuleStats?
    @State private var comparing: Comparing?
    @State private var notice: String?

    struct Comparing: Identifiable {
        var from: Profile, fromLabel: String, to: Profile, toLabel: String
        var id: String { fromLabel + toLabel }
    }
    @AppStorage("ruleStatsDays") private var statsDays = 30

    var dirty: Bool { detail.map { $0.current.profile != draft } ?? false }

    var body: some View {
        if let detail {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Name", text: $draft.name).font(.title2.bold()).textFieldStyle(.plain)
                        Text(dirty ? "Unsaved changes to v\(detail.current.number)" : "Version \(detail.current.number) · saved \(Fmt.relative(detail.current.createdAt))")
                            .font(.caption).foregroundStyle(dirty ? .orange : .secondary)
                            .help(detail.current.id)
                    }
                    Spacer()
                    Button { export(detail.current) } label: { Label("Export…", systemImage: "square.and.arrow.up") }
                        .help(dirty ? "Save the profile's saved version (v\(detail.current.number)) as a .json file; unsaved edits aren't included" : "Save this profile as a .json file to share or import elsewhere")
                    Button { showPlayground = true } label: { Label("Test Rules…", systemImage: "testtube.2") }
                        .help("Try these rules (including unsaved changes) on a past tool result or pasted text")
                    if dirty {
                        Button("Show Changes…") { comparing = Comparing(from: detail.current.profile, fromLabel: "v\(detail.current.number)", to: draft, toLabel: "unsaved edits") }
                        Button("Revert") { draft = detail.current.profile }
                        Button("Save as v\(detail.current.number + 1)") { Task { await save() } }.keyboardShortcut("s").buttonStyle(.borderedProminent)
                    }
                }
                .padding(12)
                if let file = detail.syncedFile {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.badge.arrow.up").foregroundStyle(.blue)
                        Text("Synced from \(Fmt.shortPath(file)). When the file changes, it replaces edits made here.").font(.callout).lineLimit(2)
                            .help(file)
                        Spacer()
                        Button("Write to File") {
                            Task {
                                if dirty { await save() }
                                _ = await model.perform { try await $0.writeProfileToFile(profileId) }
                            }
                        }
                        .help(dirty ? "Save as a new version, then write it to the file" : "Write the current version to the file")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.blue.opacity(0.08))
                }
                Divider()
                Form {
                    Section {
                        TextField("Description", text: $draft.description, prompt: Text("What this profile is for"), axis: .vertical).labelsHidden()
                    } header: {
                        Text("Description")
                    }
                    Section {
                        TextField("Study purpose", text: Binding(get: { draft.defaults.purpose ?? "" },
                                                                 set: { draft.defaults.purpose = $0.isEmpty ? nil : $0 }),
                                  prompt: Text("e.g. Do agents re-check a package's version when the docs disagree with the registry?"),
                                  axis: .vertical).labelsHidden()
                    } header: {
                        Text("Study purpose")
                    } footer: {
                        Text("Sent to the rewrite agent with every rewrite, so it knows why the changes are wanted and declines less often without reason. Changing it makes experiments rewrite again.")
                    }
                    Section("Defaults") {
                        TextField("Rewrite model", text: $draft.defaults.model)
                        TextField("Decline fallback models", text: Binding(
                            get: { (draft.defaults.declineFallbackModels ?? []).joined(separator: ", ") },
                            set: { draft.defaults.declineFallbackModels = ProfileDefaults.cleanModels($0.components(separatedBy: ",")) }),
                                  prompt: Text("e.g. ollama:llama3.1"))
                            .help("When the rewrite model declines, the same request goes to these models in order. Each decline and the model that finally rewrote are recorded.")
                        Picker("On rewrite failure", selection: $draft.defaults.onFailure) {
                            Text("Pass original through").tag(FailurePolicy.passOriginal)
                            Text("Invalidate experiment trial").tag(FailurePolicy.invalidateTrial)
                        }
                        Stepper("Max input: \(draft.defaults.maxInputChars) chars", value: $draft.defaults.maxInputChars, in: 1000...2_000_000, step: 10_000)
                        Stepper("Timeout: \(Int(draft.defaults.timeoutSeconds)) s", value: $draft.defaults.timeoutSeconds, in: 5...120, step: 5)
                        BudgetField(label: "Daily budget for this profile", value: $draft.defaults.dailyBudgetUSD)
                        Toggle(isOn: $draft.defaults.shadow) {
                            Text("Shadow mode: compute rewrites but don't apply them")
                            Text("Claude always gets the original; each tool result records what the rewrite would have changed. A safe way to try rules in real sessions (rewrites still cost money). Not used in experiment trials.")
                        }
                        Toggle(isOn: $draft.defaults.review) {
                            Text("Review rewrites before Claude sees them")
                            Text("Claude waits while you approve or reject each AI rewrite; unanswered ones send the original. Not used in experiment trials.")
                        }
                        if draft.defaults.review {
                            Stepper("Wait for a review: \(Int(draft.defaults.reviewTimeoutSeconds)) s", value: $draft.defaults.reviewTimeoutSeconds,
                                    in: ProfileDefaults.reviewTimeoutRange, step: 15)
                        }
                    }
                    Section {
                        ForEach($draft.rules) { $rule in
                            DisclosureGroup {
                                RuleEditor(rule: $rule)
                            } label: {
                                HStack {
                                    Toggle("", isOn: $rule.enabled).labelsHidden().help(rule.enabled ? "Enabled" : "Disabled")
                                    Text(rule.name.isEmpty ? "Untitled rule" : rule.name).bold().foregroundStyle(rule.enabled ? .primary : .secondary)
                                    Text(rule.match.tools.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                                    if rule.match.stage == .page { Badge(text: "page", color: .teal) }
                                    if rule.match.stage == .input { Badge(text: "input", color: .blue) }
                                    if rule.isRedaction { Badge(text: "redact", color: .orange) }
                                    if rule.isReplacement { Badge(text: "replace", color: .green) }
                                    if rule.match.classifier != nil { Badge(text: "classifier", color: .purple) }
                                    if let s = rule.match.sample, s < 1 { Badge(text: Fmt.share(s), color: .indigo).help("Applies to \(Fmt.share(s)) of matching tool results") }
                                    if let use = stats?.rules.first(where: { $0.ruleId == rule.id }) { RuleUseChip(use: use, days: statsDays) }
                                    if !FormLogic.ruleProblems(rule).isEmpty {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(FormLogic.ruleProblems(rule).joined(separator: "\n"))
                                    }
                                    Spacer()
                                    ruleActions(rule)
                                    Button(role: .destructive) { draft.rules.removeAll { $0.id == rule.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                                }
                            }
                        }
                        .onMove { draft.rules.move(fromOffsets: $0, toOffset: $1) }
                        if draft.rules.isEmpty {
                            Text("No rules yet: sessions using this profile are recorded but never changed.").font(.callout).foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("Add rule") {
                                draft.rules.append(Rule(name: "New rule", match: RuleMatch(tools: ["WebFetch"]), instructions: ""))
                            }
                            Button("Paste Rule") { pasteRule() }
                                .help("Add a rule copied with Copy as JSON (from this or another profile, or a teammate)")
                        }
                        if let notice {
                            Text(notice).font(.callout).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Rules (applied in order; later rules take priority)")
                    }
                    ProfileTestsSection(draft: $draft)
                    if let stats { RuleUsageSection(stats: stats, days: $statsDays, hasPurpose: draft.defaults.purpose != nil,
                                                      hasFallback: draft.defaults.declineFallbackModels != nil) }
                    Section("Version history") {
                        ForEach(detail.versions) { v in
                            HStack {
                                Text("v\(v.number)").bold().frame(width: 34, alignment: .leading)
                                Text(v.createdAt.formatted(date: .abbreviated, time: .shortened))
                                Text(Fmt.plural(v.profile.rules.count, "rule")).foregroundStyle(.secondary)
                                Spacer()
                                if v.id == detail.current.id {
                                    Badge(text: "current", color: .green)
                                } else {
                                    Button("Compare with v\(detail.current.number)") {
                                        comparing = Comparing(from: v.profile, fromLabel: "v\(v.number)", to: detail.current.profile, toLabel: "v\(detail.current.number)")
                                    }
                                    .buttonStyle(.borderless)
                                    Button("Load into editor") { draft = v.profile }.buttonStyle(.borderless)
                                }
                            }
                            .help(v.id)
                        }
                    }
                }
                .formStyle(.grouped)
            }
            .sheet(isPresented: $showPlayground) { PlaygroundSheet(draft: draft) }
            .sheet(item: $comparing) { c in ProfileCompareSheet(from: c.from, fromLabel: c.fromLabel, to: c.to, toLabel: c.toLabel) }
            .onChange(of: model.profiles.first { $0.id == profileId }?.currentVersionId) { _, vid in
                // A new version from elsewhere (a synced file, the CLI, MCP): show it unless there are unsaved edits.
                if let vid, vid != detail.current.id, !dirty { Task { await load() } }
            }
            .task(id: "\(statsDays)/\(detail.current.id)") { stats = await model.perform { try await $0.ruleStats(profileId, days: statsDays) } }
        } else {
            ProgressView().task { await load() }
        }
    }

    /// Duplicate, copy to another profile, or copy as JSON. Copies get a new id and a free name.
    func ruleActions(_ rule: Rule) -> some View {
        Menu {
            Button("Duplicate") {
                if let copy = RuleCopy.duplicate(ruleId: rule.id, in: &draft) {
                    notice = "Added “\(copy.name)”, switched off: edit it, switch it on and save."
                }
            }
            CopyRuleItems(rule: rule, excluding: profileId) { notice = $0 }
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Duplicate this rule, copy it to another profile, or copy it as JSON")
    }

    func pasteRule() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            notice = "The clipboard has no text."
            return
        }
        do {
            let copy = RuleCopy.append(try RuleCopy.decodeRule(Data(text.utf8)), to: &draft)
            notice = "Added “\(copy.name)”. Save to keep it."
        } catch { notice = (error as? RuleCopy.LookupError)?.description ?? String(describing: error) }
    }

    func export(_ version: ProfileVersionInfo) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = FormLogic.exportFileName(version.profile.name)
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try DioramaCoding.prettyEncoder.encode(version.profile).write(to: url) } catch { model.report(error) }
    }

    func load() async {
        if let d = await model.perform({ try await $0.profile(profileId) }) {
            detail = d
            draft = d.current.profile
        }
    }

    func save() async {
        if let d = await model.perform({ try await $0.updateProfile(profileId, draft) }) {
            detail = d
            draft = d.current.profile
            notice = nil
            await model.refreshProfiles()
        }
    }
}

struct RuleEditor: View {
    static func label(_ p: RedactSpec.Preset) -> String {
        switch p {
        case .secrets: "Secrets (keys, tokens)"
        case .emails: "Email addresses"
        case .ipAddresses: "IP addresses"
        }
    }

    @Binding var rule: Rule
    @State private var inputText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let problems = FormLogic.ruleProblems(rule)
            TextField("Name", text: $rule.name)
            TextField("Tools (comma-separated, * wildcard)", text: Binding(
                get: { rule.match.tools.joined(separator: ", ") },
                set: { rule.match.tools = FormLogic.parseList($0) }))
            TextField("Input patterns (field=regex, one per line)", text: Binding(
                get: { FormLogic.formatInputPatterns(rule.match.input) },
                set: { rule.match.input = FormLogic.parseInputPatterns($0) }), axis: .vertical)
            TextField("Content regex (optional)", text: Binding(get: { rule.match.content ?? "" }, set: { rule.match.content = $0.isEmpty ? nil : $0 }))
            HStack {
                Toggle("Apply to a sample", isOn: Binding(get: { rule.match.sample != nil }, set: { rule.match.sample = $0 ? 0.5 : nil }))
                if let share = rule.match.sample {
                    Slider(value: Binding(get: { share }, set: { rule.match.sample = ($0 * 20).rounded() / 20 }), in: 0.05...1).frame(maxWidth: 200)
                    Text(Fmt.share(share)).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            .help("Change only some of the matching tool results (chosen per result, the same every time), so you can compare changed and unchanged results in one session.")
            Picker("Action", selection: Binding(
                get: { rule.isReplacement ? 2 : rule.isRedaction ? 1 : 0 },
                set: { action in
                    rule.redact = action == 1 ? (rule.redact ?? RedactSpec()) : nil
                    rule.replace = action == 2 ? (rule.replace ?? [Replacement(find: "", with: "")]) : nil
                    if action != 0 { rule.match.classifier = nil }
                })) {
                Text("Rewrite with AI").tag(0)
                Text("Replace text (no AI)").tag(2)
                Text("Redact (no AI)").tag(1)
            }
            .pickerStyle(.segmented)
            Picker("Applies to", selection: $rule.match.stage) {
                Text("Tool result (what Claude receives)").tag(RuleStage.result)
                Text("WebFetch page, before summarization").tag(RuleStage.page)
                Text("Tool input, before the call (you approve each change)").tag(RuleStage.input)
            }
            Toggle("Also rewrite error results", isOn: $rule.match.includeErrors)
            if rule.match.stage == .page && !rule.match.tools.allSatisfy({ $0 == "WebFetch" }) {
                Text("Page-stage rules only apply to WebFetch.").font(.caption).foregroundStyle(.secondary)
            }
            if let items = rule.replace {
                Text("Find and replace before Claude (and any AI rewrite) sees the result").font(.caption)
                ForEach(items.indices, id: \.self) { i in
                    ReplacementRow(item: Binding(get: { rule.replace?[safe: i] ?? Replacement(find: "", with: "") }, set: { if rule.replace?.indices.contains(i) == true { rule.replace?[i] = $0 } }),
                                   remove: items.count > 1 ? { rule.replace?.remove(at: i) } : nil)
                }
                Button("Add replacement") { rule.replace?.append(Replacement(find: "", with: "")) }.buttonStyle(.borderless)
                Text("Every occurrence is replaced, exactly as written (unless you choose otherwise). Free and instant, with no model involved. Runs after redaction and before any AI rule.")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if let spec = rule.redact {
                Text("Mask before Claude (and any AI rewrite) sees the result").font(.caption)
                HStack(spacing: 16) {
                    ForEach(RedactSpec.Preset.allCases, id: \.self) { preset in
                        Toggle(Self.label(preset), isOn: Binding(
                            get: { spec.presets.contains(preset) },
                            set: { on in
                                var s = rule.redact ?? RedactSpec()
                                s.presets = RedactSpec.Preset.allCases.filter { $0 == preset ? on : s.presets.contains($0) }
                                rule.redact = s
                            }))
                        .toggleStyle(.checkbox)
                    }
                }
                TextField("Custom patterns (regex, one per line)", text: Binding(
                    get: { spec.patterns.joined(separator: "\n") },
                    set: { rule.redact?.patterns = $0.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }),
                          axis: .vertical)
                Text("Matches become [REDACTED:kind]. Redaction runs first, costs nothing, and still applies when the budget is used up or a rewrite fails.")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Toggle("Only when a model answers yes to a question about the content", isOn: Binding(
                    get: { rule.match.classifier != nil },
                    set: { rule.match.classifier = $0 ? (rule.match.classifier ?? RuleClassifier(question: "")) : nil }))
                if rule.match.classifier != nil {
                    TextField("Question, e.g. “Does this page announce a price change?”", text: Binding(
                        get: { rule.match.classifier?.question ?? "" }, set: { rule.match.classifier?.question = $0 }))
                    TextField("Classifier model (optional; default: the profile's rewrite model)", text: Binding(
                        get: { rule.match.classifier?.model ?? "" }, set: { rule.match.classifier?.model = $0.isEmpty ? nil : $0 }))
                    Text("Asked after the conditions above match, once per tool result; a “no” or a failed call leaves the result unchanged. Each question is a small API call and counts toward the budget.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("Instructions for the rewrite agent").font(.caption)
                TextEditor(text: $rule.instructions).frame(minHeight: 80).overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
                HStack {
                    TextField("Model override (optional)", text: Binding(get: { rule.model ?? "" }, set: { rule.model = $0.isEmpty ? nil : $0 }))
                    Picker("Context", selection: $rule.context) {
                        Text("Minimal").tag(ContextMode.none)
                        Text("Include task").tag(ContextMode.task)
                    }
                }
            }
            ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            Text("Rule id: \(rule.id)").font(.caption2.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
        }
        .padding(.vertical, 4)
    }
}

/// A rule's usage in its row: how often it matched in the chosen window.
private struct RuleUseChip: View {
    let use: ProfileRuleStats.RuleUse
    let days: Int

    var body: some View {
        Text(use.matched == 0 ? "never matched" : "\(use.matched)× · \(use.rewritten) rewritten")
            .font(.caption).monospacedDigit().foregroundStyle(use.matched == 0 ? .orange : .secondary)
            .help(use.matched == 0 ? "No tool result matched this rule \(RuleUsageSection.window(days))." : RuleUsageSection.detail(use))
    }
}

/// How the profile's rules were used: matches, outcomes, classifier answers and cost per rule.
struct RuleUsageSection: View {
    let stats: ProfileRuleStats
    @Binding var days: Int
    /// The profile has a study purpose (otherwise declines suggest adding one).
    var hasPurpose = false
    /// The profile has decline fallback models.
    var hasFallback = false

    static func window(_ days: Int) -> String { days == 0 ? "so far" : "in the last \(Fmt.plural(days, "day"))" }

    static func detail(_ u: ProfileRuleStats.RuleUse) -> String {
        var parts = ["\(u.rewritten) rewritten, \(u.unchanged) unchanged, \(u.failed) failed"
            + (u.declined > 0 ? ", \(u.declined) declined" : "")
            + (u.rescued > 0 ? " (\(u.rescued) by a decline fallback)" : ""), "in \(Fmt.plural(u.sessions, "session"))"]
        if u.classifierYes + u.classifierNo > 0 { parts.append("classifier \(u.classifierYes) yes / \(u.classifierNo) no") }
        if u.shared > 0 { parts.append("\(u.shared) shared with other rules") }
        if let last = u.lastMatchedAt { parts.append("last \(Fmt.relative(last))") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Section {
            if stats.rules.isEmpty {
                Text("No rules.").foregroundStyle(.secondary)
            }
            ForEach(stats.rules) { u in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(u.name).fontWeight(.medium)
                        if !u.inCurrentVersion { Badge(text: "older version", color: .secondary) }
                        Spacer()
                        Text(u.matched == 0 ? "never matched" : "\(u.matched)×").monospacedDigit().foregroundStyle(u.matched == 0 ? .orange : .primary)
                        Text(Fmt.money(u.costUSD)).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 64, alignment: .trailing)
                    }
                    if u.matched > 0 {
                        OutcomeBar(use: u)
                        Text(Self.detail(u)).font(.caption).foregroundStyle(.secondary)
                        if u.declined > 0 {
                            Label("The rewrite agent declined this rule \(Fmt.plural(u.declined, "time")); the original was forwarded. The session timelines have its reasons."
                                  + (hasPurpose ? "" : " A study purpose for the profile can prevent needless declines.")
                                  + (hasFallback ? "" : " Decline fallback models can rewrite what the first model declines."),
                                  systemImage: "hand.raised")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            HStack {
                Text("Usage")
                Spacer()
                Picker("Window", selection: $days) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("All time").tag(0)
                }
                .labelsHidden().fixedSize()
            }
        } footer: {
            Text("\(Fmt.plural(stats.toolResults, "tool result")) matched \(Self.window(days)), \(Fmt.money(stats.costUSD)) in rewrite-agent calls, across all versions. "
                + "A result several rules matched counts for each. Experiment trials aren't included.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Rewritten, unchanged, failed and declined shares of a rule's matches.
private struct OutcomeBar: View {
    let use: ProfileRuleStats.RuleUse

    var body: some View {
        GeometryReader { g in
            let total = max(Double(use.matched), 1)
            HStack(spacing: 1) {
                ForEach([(use.rewritten, Color.purple), (use.unchanged, Color.secondary.opacity(0.4)), (use.failed, Color.red), (use.declined, Color.orange)], id: \.1) { n, c in
                    if n > 0 { c.frame(width: max(2, g.size.width * Double(n) / total - 1)) }
                }
            }
        }
        .frame(height: 5).clipShape(Capsule())
    }
}

/// One find → with of a replacement rule.
private struct ReplacementRow: View {
    @Binding var item: Replacement
    var remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField("Find, e.g. 30 derece", text: $item.find)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                TextField("Replace with, e.g. 5 derece", text: $item.with)
                if let remove {
                    Button(role: .destructive, action: remove) { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                }
            }
            HStack(spacing: 14) {
                Toggle("Whole words", isOn: $item.wholeWord).help("“30” won't match inside “300”")
                Toggle("Ignore case", isOn: $item.ignoreCase)
                Toggle("First only", isOn: $item.firstOnly).help("Only the first occurrence in the tool result")
                Toggle("Regex", isOn: $item.regex).help("Find is a regular expression; Replace may use $1, $2, …")
            }
            .toggleStyle(.checkbox).font(.caption)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
