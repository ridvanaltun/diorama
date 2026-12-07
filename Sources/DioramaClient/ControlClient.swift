import DioramaCore
import Darwin
import Foundation

public struct ClientError: Error, CustomStringConvertible, Sendable {
    public let status: Int
    public let message: String
    public var description: String { status > 0 ? "\(message) (HTTP \(status))" : message }
    public init(status: Int = 0, _ message: String) {
        self.status = status
        self.message = message
    }
}

/// Typed client for the daemon's control API (shared by the CLI and the app).
public struct ControlClient: Sendable {
    public let info: DaemonInfo
    let session: URLSession

    public init(info: DaemonInfo) {
        self.info = info
        let cfg = URLSessionConfiguration.ephemeral
        // Hook calls can wait for a rewrite and then a review (review mode).
        cfg.timeoutIntervalForRequest = 300
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)
    }

    // MARK: Connecting

    /// Reads `daemon.json`, verifies the daemon answers, and optionally starts it. With `autostart`,
    /// an idle daemon older than `currentVersion` (left running by an earlier install) is stopped
    /// and replaced; a busy one is kept, and `HealthInfo.isOutdated` tells the caller.
    public static func connect(paths: DioramaPaths = .default(), autostart: Bool = true, daemonExecutable: String? = nil, timeout: TimeInterval = 15,
                               currentVersion: String = DioramaVersion.current) async throws -> ControlClient {
        if let info = DaemonInfo.read(from: paths.daemonInfo) {
            let c = ControlClient(info: info)
            if let h = try? await c.health() {
                guard autostart, h.isOutdated(comparedTo: currentVersion), h.isIdle else { return c }
                await c.stopAndWait()
            }
        }
        guard autostart else { throw ClientError("The Diorama daemon is not running. Start it with `diorama daemon start`.") }
        guard let exe = daemonExecutable ?? DaemonLauncher.locate() else {
            throw ClientError("Could not find the `dioramad` executable. Reinstall Diorama or set DIORAMA_DAEMON.")
        }
        try DaemonLauncher.spawn(executable: exe, paths: paths)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try await Task.sleep(for: .milliseconds(150))
            if let info = DaemonInfo.read(from: paths.daemonInfo) {
                let c = ControlClient(info: info)
                if (try? await c.health()) != nil { return c }
            }
        }
        throw ClientError("The Diorama daemon did not start within \(Int(timeout))s; see \(paths.logs.appendingPathComponent("dioramad.log").path)")
    }

    // MARK: Transport

    func request<T: Decodable>(_ method: String, _ path: String, query: [String: String] = [:], body: (some Encodable)? = Optional<String>.none, as: T.Type = T.self) async throws -> T {
        // `path` segments are already percent-encoded (urlPathEscaped); appendingPathComponent would encode them twice.
        var comps = URLComponents(url: info.controlBaseURL, resolvingAgainstBaseURL: false)!
        comps.percentEncodedPath = comps.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
            ? "/" + path : comps.percentEncodedPath + (comps.percentEncodedPath.hasSuffix("/") ? "" : "/") + path
        if !query.isEmpty { comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.setValue("Bearer \(info.controlToken)", forHTTPHeaderField: "authorization")
        if let body {
            req.httpBody = try DioramaCoding.encoder.encode(body)
            req.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = (try? DioramaCoding.decoder.decode(APIErrorBody.self, from: data))?.error ?? String(decoding: data, as: UTF8.self)
            throw ClientError(status: status, msg)
        }
        do {
            return try DioramaCoding.decoder.decode(T.self, from: data)
        } catch {
            throw ClientError(status: status, "could not decode \(T.self) from \(path): \(error)")
        }
    }

    // MARK: Endpoints

    public func health() async throws -> HealthInfo { try await request("GET", "health") }
    public func doctor() async throws -> DoctorReport { try await request("GET", "doctor") }
    public func settings() async throws -> DioramaSettings { try await request("GET", "settings") }
    public func saveSettings(_ s: DioramaSettings) async throws -> DioramaSettings { try await request("PUT", "settings", body: s) }
    public func keyStatus() async throws -> KeyStatus { try await request("GET", "key") }
    public func setKey(_ key: String) async throws -> KeyStatus { try await request("PUT", "key", body: SetKeyRequest(key: key)) }
    public func deleteKey() async throws -> KeyStatus { try await request("DELETE", "key") }
    public func shutdown() async throws { let _: [String: String] = try await request("POST", "shutdown") }
    /// Write with AI: a session prompt drafted from the goal (uses the rewrite key; counts toward the daily budget).
    public func assistPrompt(goal: String, currentPrompt: String?, tools: [String]) async throws -> PromptAssistResult {
        try await request("POST", "prompt-assist", body: PromptAssistBody(goal: goal, currentPrompt: currentPrompt, tools: tools))
    }

    /// Asks the daemon to stop and waits (up to `timeout`) until its process has exited, so a
    /// new daemon can take the single-instance lock.
    public func stopAndWait(timeout: TimeInterval = 10) async {
        try? await shutdown()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            // An in-process daemon (tests) can't exit; it has stopped once it stops answering.
            let running = info.pid == getpid() ? (try? await health()) != nil : kill(info.pid, 0) == 0
            if !running { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
    public func applyRetention() async throws -> MaintenanceResult { try await request("POST", "maintenance/retention") }
    /// Sizes and counts of what Diorama's data folder holds.
    public func storageUsage() async throws -> StorageUsage { try await request("GET", "storage") }
    /// Permanently deletes archived sessions and experiments older than the given days (`dryRun` only counts them).
    public func purgeArchived(_ r: PurgeRequest) async throws -> PurgeResult { try await request("POST", "storage/purge", body: r) }

    public func templates() async throws -> [Profile] { try await request("GET", "templates") }
    public func hook(_ event: HookEvent) async throws -> HookReply { try await request("POST", "hook", body: event) }
    public func playground(_ r: PlaygroundRequest) async throws -> PlaygroundResult { try await request("POST", "playground", body: r) }
    public func whatIf(_ r: WhatIfRequest) async throws -> WhatIfResult { try await request("POST", "whatif", body: r) }
    public func spend() async throws -> SpendSummary { try await request("GET", "spend") }
    /// Adds a recorded tool result to a profile's rule tests, expecting the rules that match it now (saves a new version).
    public func addRuleTest(_ profile: String, decisionId: String, name: String? = nil) async throws -> ProfileDetail {
        try await request("POST", "profiles/\(profile.urlPathEscaped)/tests", body: AddRuleTestRequest(decisionId: decisionId, name: name))
    }
    /// Runs a profile's rule tests (matching only, free): a saved profile by name or id, or an unsaved one.
    public func runProfileTests(_ ref: String? = nil, profile: Profile? = nil) async throws -> [ProfileTestResult] {
        try await request("POST", "profile-tests", body: ProfileTestRequest(profileRef: ref, profile: profile))
    }
    public func launchers() async throws -> [Launcher] { try await request("GET", "launchers") }
    /// Replaces the saved launchers.
    @discardableResult
    public func saveLaunchers(_ list: [Launcher]) async throws -> [Launcher] { try await request("PUT", "launchers", body: list) }
    /// Watched profile folders and what syncing their files did.
    public func profileFolders() async throws -> [ProfileFolderStatus] { try await request("GET", "profile-folders") }
    /// Starts (or stops) syncing profile files from a folder; returns the folders after syncing.
    @discardableResult
    public func setProfileFolder(_ path: String, watched: Bool) async throws -> [ProfileFolderStatus] {
        try await request("POST", "profile-folders/\(watched ? "add" : "remove")", body: FolderDefault(path: path, profile: nil))
    }
    @discardableResult
    public func syncProfileFolders() async throws -> [ProfileFolderStatus] { try await request("POST", "profile-folders/sync") }
    /// Writes a synced profile's current version back to its file.
    public func writeProfileToFile(_ profile: String) async throws -> String {
        let out: [String: String] = try await request("POST", "profiles/\(profile.urlPathEscaped)/write-file")
        return out["path"] ?? ""
    }
    /// Project folders with a default profile.
    public func folderDefaults() async throws -> [FolderDefault] { try await request("GET", "folders") }
    /// The default that applies to `path` (its own or the nearest parent's), if any.
    public func folderDefault(for path: String) async throws -> FolderDefault? { (try await request("GET", "folders", query: ["path": path]) as [FolderDefault]).first }
    /// Sets (or with nil, removes) a folder's default profile.
    @discardableResult
    public func setFolderDefault(_ path: String, profile: String?) async throws -> FolderDefault {
        try await request("PUT", "folders", body: FolderDefault(path: path, profile: profile))
    }
    /// Spending per day for the last `days` days (1–366).
    public func spendHistory(days: Int = 30) async throws -> SpendHistory { try await request("GET", "spend/history", query: ["days": String(days)]) }
    public func search(_ query: String, rewrittenOnly: Bool = false, sessionId: String? = nil, limit: Int = 50) async throws -> [SearchHit] {
        var q = ["q": query, "limit": String(limit)]
        if rewrittenOnly { q["rewritten"] = "1" }
        if let sessionId { q["session"] = sessionId }
        return try await request("GET", "search", query: q)
    }
    public func recentToolResults(limit: Int = 50) async throws -> [RecentToolResult] { try await request("GET", "decisions", query: ["limit": String(limit)]) }
    /// `archived`: "hide" (default), "only" or "all".
    public func profiles(archived: String = "hide") async throws -> [ProfileSummary] {
        try await request("GET", "profiles", query: archived == "hide" ? [:] : ["archived": archived])
    }
    public func profile(_ id: String) async throws -> ProfileDetail { try await request("GET", "profiles/\(id.urlPathEscaped)") }
    /// Per-rule usage over the last `days` days (0 = all time).
    public func ruleStats(_ profile: String, days: Int = 30, includeTrials: Bool = false) async throws -> ProfileRuleStats {
        try await request("GET", "profiles/\(profile.urlPathEscaped)/stats", query: ["days": String(days), "trials": includeTrials ? "1" : "0"])
    }
    public func createProfile(_ p: Profile) async throws -> ProfileVersionInfo { try await request("POST", "profiles", body: p) }
    public func updateProfile(_ id: String, _ p: Profile) async throws -> ProfileDetail { try await request("PUT", "profiles/\(id.urlPathEscaped)", body: p) }
    public func archiveProfile(_ id: String) async throws { let _: [String: String] = try await request("DELETE", "profiles/\(id.urlPathEscaped)") }
    /// Brings an archived profile back (by id or name); fails when an active profile has its name.
    public func unarchiveProfile(_ id: String) async throws -> ProfileDetail { try await request("POST", "profiles/\(id.urlPathEscaped)/unarchive") }
    /// Points folder defaults, launchers and hooks that name `id` at `to` instead; returns what moved.
    /// Version-pinned references and experiments stay.
    public func repointProfile(_ id: String, to: String) async throws -> [ProfileReference] {
        try await request("POST", "profiles/\(id.urlPathEscaped)/repoint", body: RepointProfileRequest(to: to))
    }
    /// What names the profile (folder defaults, launchers, hooks, its file, experiments).
    public func profileReferences(_ id: String) async throws -> [ProfileReference] { try await request("GET", "profiles/\(id.urlPathEscaped)/references") }

    /// `archived`: "hide" (default), "only" or "all".
    public func sessions(kind: SessionKind? = nil, tag: String? = nil, archived: String = "hide", limit: Int = 200) async throws -> [SessionInfo] {
        var q = ["limit": String(limit), "archived": archived]
        if let kind { q["kind"] = kind.rawValue }
        if let tag { q["tag"] = tag }
        return try await request("GET", "sessions", query: q)
    }
    /// Switches a rule (id, name, or "session-prompt") off or back on for one session.
    @discardableResult
    public func setSessionRule(_ sessionId: String, rule: String, enabled: Bool) async throws -> SessionInfo {
        try await request("POST", "sessions/\(sessionId)/rules/\(rule.urlPathEscaped)/\(enabled ? "on" : "off")")
    }
    /// Archives (or unarchives) sessions; returns how many changed. Running sessions are skipped.
    @discardableResult
    public func archiveSessions(_ r: ArchiveRequest) async throws -> Int {
        let out: [String: Int] = try await request("POST", "sessions/archive", body: r)
        return out["changed"] ?? 0
    }
    /// Renames a session or sets its notes or tags (nil fields stay as they are).
    public func annotate(_ id: String, _ a: SessionAnnotations) async throws -> SessionInfo { try await request("PUT", "sessions/\(id)/annotations", body: a) }
    /// Tags in use, most used first.
    public func sessionTags() async throws -> [String] { try await request("GET", "session-tags") }
    public func createSession(_ spec: SessionSpec) async throws -> SessionLaunch { try await request("POST", "sessions", body: spec) }
    public func session(_ id: String) async throws -> SessionInfo { try await request("GET", "sessions/\(id)") }
    /// The rules a session ran with (its pinned profile version's rules, then its session prompt as a
    /// rule with id `session-prompt`), for copying into a profile.
    public func sessionRules(_ id: String) async throws -> [Rule] {
        try await sessionRules(session(id))
    }
    public func sessionRules(_ s: SessionInfo) async throws -> [Rule] {
        var version: Profile?
        if let pid = s.profileId, let vid = s.profileVersionId {
            version = try await profile(pid).versions.first { $0.id == vid }?.profile
        }
        return RuleCopy.sessionRules(profileVersion: version, prompt: s.prompt, sessionName: s.name)
    }
    public func endSession(_ id: String) async throws -> SessionInfo { try await request("POST", "sessions/\(id)/end") }
    /// Pauses or resumes steering for one session.
    public func setPaused(_ id: String, _ paused: Bool) async throws -> SessionInfo { try await request("POST", "sessions/\(id)/\(paused ? "pause" : "resume")") }
    /// Pauses or resumes steering everywhere.
    /// Decided tool results as CSV or JSON Lines. `days` 0 = all time; `profile` by name or id.
    public func exportDecisions(format: DataExport.Format = .csv, days: Int = 0, sessionId: String? = nil, profile: String? = nil,
                                includeTrials: Bool = true, rewrittenOnly: Bool = false, includeTexts: Bool = false) async throws -> DecisionExport {
        var q = ["format": format.rawValue, "days": String(days), "trials": includeTrials ? "1" : "0"]
        if let sessionId { q["session"] = sessionId }
        if let profile { q["profile"] = profile }
        if rewrittenOnly { q["rewritten"] = "1" }
        if includeTexts { q["texts"] = "1" }
        return try await request("GET", "export/decisions", query: q)
    }

    /// Rewrites waiting for approval (review mode).
    public func pendingReviews() async throws -> [PendingReview] { try await request("GET", "reviews") }
    public func resolveReview(_ id: String, approve: Bool) async throws {
        let _: [String: String] = try await request("POST", "reviews/\(id.urlPathEscaped)/\(approve ? "approve" : "reject")")
    }
    public func setSteeringPaused(_ paused: Bool) async throws -> DioramaSettings { try await request("POST", "steering/\(paused ? "pause" : "resume")") }
    public func timeline(_ id: String) async throws -> Timeline { try await request("GET", "sessions/\(id)/timeline") }
    /// Whether each rewritten result in a session shows up in what Claude did next (heuristic).
    public func impact(_ sessionId: String) async throws -> [DecisionImpact] { try await request("GET", "sessions/\(sessionId)/impact") }
    /// Two sessions side by side (built from their timelines).
    public func compareSessions(_ a: String, _ b: String) async throws -> SessionComparison {
        async let x = timeline(a)
        async let y = timeline(b)
        return SessionComparison.make(try await x, try await y)
    }
    /// A session's audit trail as a document: "md" or "html".
    public func sessionReport(_ sessionId: String, format: String = "md") async throws -> String {
        let r: [String: String] = try await request("GET", "sessions/\(sessionId)/report", query: ["format": format])
        return r["content"] ?? ""
    }
    public func experimentDraft(sessionId: String, trials: Int = 5) async throws -> ExperimentDraft {
        try await request("GET", "sessions/\(sessionId)/experiment-draft", query: ["trials": String(trials)])
    }
    public func decision(_ toolUseId: String) async throws -> DecisionDetail { try await request("GET", "decisions/\(toolUseId.urlPathEscaped)") }
    public func exchange(_ id: Int64) async throws -> ExchangeSummary { try await request("GET", "exchanges/\(id)") }
    public func exchangeRaw(_ id: Int64) async throws -> ExchangeRawPayload { try await request("GET", "exchanges/\(id)/raw") }
    public func events(session: String? = nil, after: Int64 = 0) async throws -> [SessionEvent] {
        var q = ["after": String(after)]
        if let session { q["session"] = session }
        return try await request("GET", "events", query: q)
    }

    /// `archived`: "hide" (default), "only" or "all".
    public func experiments(archived: String = "hide") async throws -> [ExperimentInfo] {
        try await request("GET", "experiments", query: archived == "hide" ? [:] : ["archived": archived])
    }
    /// Hides an experiment from the list, or shows it again; its runs stay. Fails while a run is in progress.
    public func setExperimentArchived(_ id: String, _ archived: Bool) async throws -> ExperimentInfo {
        try await request("POST", "experiments/\(id.urlPathEscaped)/\(archived ? "archive" : "unarchive")")
    }
    public func createExperiment(_ d: ExperimentDefinition) async throws -> ExperimentInfo { try await request("POST", "experiments", body: d) }
    public func experiment(_ id: String) async throws -> ExperimentInfo { try await request("GET", "experiments/\(id)") }
    public func prepareRun(experimentId: String) async throws -> RunSummary { try await request("POST", "experiments/\(experimentId)/runs") }
    public func run(_ id: String) async throws -> RunSummary { try await request("GET", "runs/\(id)") }
    public func startRun(_ id: String, confirmationToken: String) async throws -> RunSummary {
        try await request("POST", "runs/\(id)/start", body: StartRunRequest(confirmationToken: confirmationToken))
    }
    public func cancelRun(_ id: String) async throws -> RunSummary { try await request("POST", "runs/\(id)/cancel") }
    public func comparison(_ runId: String) async throws -> RunComparison { try await request("GET", "runs/\(runId)/comparison") }
    /// Several runs of one experiment pooled (all completed runs when `runIds` is nil).
    public func pooledComparison(experimentId: String, runIds: [String]? = nil) async throws -> RunComparison {
        try await request("GET", "experiments/\(experimentId)/comparison", query: runIds.map { ["runs": $0.joined(separator: ",")] } ?? [:])
    }
    public func pooledReport(experimentId: String, runIds: [String]? = nil, format: String) async throws -> String {
        var q = ["format": format]
        if let runIds { q["runs"] = runIds.joined(separator: ",") }
        let r: [String: String] = try await request("GET", "experiments/\(experimentId)/report", query: q)
        return r["content"] ?? ""
    }
    public func report(_ runId: String, format: String) async throws -> String {
        let r: [String: String] = try await request("GET", "runs/\(runId)/report", query: ["format": format])
        return r["content"] ?? ""
    }
    public func trialTranscript(_ id: String) async throws -> String {
        let r: [String: String] = try await request("GET", "trials/\(id)/transcript")
        return r["content"] ?? ""
    }

    /// Live events (server-sent events). The stream ends when the daemon goes away.
    public func eventStream(session filter: String? = nil) -> AsyncThrowingStream<SessionEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var comps = URLComponents(url: info.controlBaseURL.appendingPathComponent("events/stream"), resolvingAgainstBaseURL: false)!
                if let filter { comps.queryItems = [URLQueryItem(name: "session", value: filter)] }
                var req = URLRequest(url: comps.url!)
                req.setValue("Bearer \(info.controlToken)", forHTTPHeaderField: "authorization")
                req.timeoutInterval = 3600
                do {
                    let (bytes, response) = try await session.bytes(for: req)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ClientError("event stream rejected") }
                    var data = ""
                    for try await line in bytes.lines {
                        if line.hasPrefix("data: ") {
                            data += String(line.dropFirst(6))
                            if let ev = try? DioramaCoding.decoder.decode(SessionEvent.self, from: Data(data.utf8)) {
                                continuation.yield(ev)
                                data = ""
                            }
                        } else if line.isEmpty {
                            data = ""
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension String {
    var urlPathEscaped: String { addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? self }
}

/// Locates and starts `dioramad` as a detached background process.
public enum DaemonLauncher {
    public static func locate(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let fm = FileManager.default
        if let p = environment["DIORAMA_DAEMON"], fm.isExecutableFile(atPath: p) { return p }
        var candidates: [String] = []
        // Inside Diorama.app the daemon and CLI live in Contents/Helpers.
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/dioramad").path)
        if let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            candidates.append(exe.deletingLastPathComponent().appendingPathComponent("dioramad").path)
        }
        let argv0 = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        candidates.append(argv0.deletingLastPathComponent().appendingPathComponent("dioramad").path)
        candidates += ["/Applications/Diorama.app/Contents/Helpers/dioramad", "\(NSHomeDirectory())/Applications/Diorama.app/Contents/Helpers/dioramad"]
        for d in (environment["PATH"] ?? "").split(separator: ":") { candidates.append("\(d)/dioramad") }
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Spawns the daemon in its own session (immune to the terminal's Ctrl-C and hangup), with
    /// output appended to `logs/dioramad.log`.
    public static func spawn(executable: String, paths: DioramaPaths, extraArguments: [String] = []) throws {
        try paths.ensureDirectories()
        let log = paths.logs.appendingPathComponent("dioramad.log").path
        var attr = posix_spawnattr_t(bitPattern: 0)
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        var actions = posix_spawn_file_actions_t(bitPattern: 0)
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, log, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
        let args = [executable, "--home", paths.home.path] + extraArguments
        var env = ProcessInfo.processInfo.environment
        env["DIORAMA_HOME"] = paths.home.path
        let cArgs = args.map { strdup($0) } + [nil]
        let cEnv = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            cArgs.forEach { free($0) }
            cEnv.forEach { free($0) }
        }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, executable, &actions, &attr, cArgs, cEnv)
        guard rc == 0 else { throw ClientError("could not start dioramad (\(String(cString: strerror(rc))))") }
    }
}

extension HealthInfo {
    /// The daemon runs an older Diorama than this build (e.g. one left running across an update).
    public func isOutdated(comparedTo current: String = DioramaVersion.current) -> Bool {
        UpdateChecker.compare(version, current) < 0
    }

    /// No routed session or experiment run would be cut off by restarting the daemon.
    public var isIdle: Bool { activeSessions == 0 && (activeRuns ?? 0) == 0 }
}
