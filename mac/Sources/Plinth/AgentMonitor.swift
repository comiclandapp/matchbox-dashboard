import Foundation

/// Metadata only: never sends prompts, tool arguments, transcripts or full working paths to the tablet.
/// Log observations are explicitly distinguished from hook/wrapper reports.
struct AgentSession {
    var id: String
    var runner: String
    var model = ""
    var project = ""
    var task = "Local session activity"
    var state = "observed"
    var source = "log"
    var updatedAt: Double = 0
    var startedAt: Double = 0
    var lastPromptAt: Double = 0
    var event = ""

    func payload(now: Double) -> [String: Any] {
        // Silence is not evidence that an agent is still working (or that it finished).
        let stale = ["running", "waiting"].contains(state) && now - updatedAt > 120
        return ["id": id, "runner": runner, "model": model, "project": project, "task": task,
                "state": stale ? "stale" : state, "reportedState": state, "source": source,
                "updatedAt": updatedAt * 1000, "startedAt": startedAt * 1000]
    }
}

final class AgentMonitor {
    static let shared = AgentMonitor()
    private let queue = DispatchQueue(label: "plinth.agents", qos: .utility)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var cache: [String: Any] = ["sessions": [], "recent": [], "loading": true]
    private var logs: [String: (inode: UInt64, offset: UInt64, session: AgentSession)] = [:]
    private let home: URL
    private let iso = ISO8601DateFormatter()

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 5)
        t.setEventHandler { [weak self] in
            guard ConfigStore.shared.bool("agents.enabled", true) else { return }
            self?.refresh()
        }
        t.resume(); timer = t
    }

    var snapshot: [String: Any] {
        lock.lock(); defer { lock.unlock() }
        return cache
    }

    private func timestamp(_ value: Any?) -> Double? {
        guard let s = value as? String else { return nil }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d.timeIntervalSince1970 }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: s)?.timeIntervalSince1970
    }

    /// Internal for fixture tests. Unknown log events do not become completion or permission signals.
    func apply(_ j: [String: Any], to s: inout AgentSession) {
        let type = j["type"] as? String ?? ""
        let p = j["payload"] as? [String: Any] ?? [:]
        let at = timestamp(j["timestamp"]) ?? s.updatedAt
        if s.runner == "codex" {
            if type == "session_meta" {
                s.id = p["id"] as? String ?? s.id
                s.project = ((p["cwd"] as? String ?? "") as NSString).lastPathComponent
            }
            if type == "turn_context" { s.model = p["model"] as? String ?? s.model }
            if type == "event_msg" {
                switch p["type"] as? String ?? "" {
                case "task_started": s.state = "running"; s.startedAt = at; s.task = "Working on a turn"
                case "task_complete": s.state = "completed"; s.task = "Turn completed"
                case "turn_aborted": s.state = "stopped"; s.task = "Turn stopped"
                default: break
                }
            }
            // Transcript events update last activity, but don't infer success from assistant text.
            s.updatedAt = max(s.updatedAt, at)
        } else {
            guard ["assistant", "user", "progress", "system"].contains(type) else { return }
            s.id = j["sessionId"] as? String ?? s.id
            if let cwd = j["cwd"] as? String { s.project = (cwd as NSString).lastPathComponent }
            if let m = j["message"] as? [String: Any], let model = m["model"] as? String, !model.hasPrefix("<") { s.model = model }
            if type == "user", j["isMeta"] as? Bool != true, j["isSidechain"] as? Bool != true,
               let message = j["message"] as? [String: Any] {
                let blocks = message["content"] as? [[String: Any]] ?? []
                if !blocks.contains(where: { $0["type"] as? String == "tool_result" }) {
                    s.lastPromptAt = max(s.lastPromptAt, at)
                }
            }
            s.updatedAt = max(s.updatedAt, at)
            s.state = "observed"; s.task = "Activity detected · status unavailable"
        }
    }

    private func readLog(_ url: URL, runner: String, size: UInt64, inode: UInt64) -> AgentSession? {
        let previous = logs[url.path]
        var s = previous?.session ?? AgentSession(id: url.deletingPathExtension().lastPathComponent, runner: runner)
        var offset: UInt64 = 0
        if let prev = previous, prev.inode == inode, prev.offset <= size { offset = prev.offset }
        else { s = AgentSession(id: url.deletingPathExtension().lastPathComponent, runner: runner) }
        if offset == size { return s }
        guard let f = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? f.close() }
        // Read the metadata header plus a bounded tail on first discovery, never entire multi-MB transcripts.
        if offset == 0, let head = try? f.read(upToCount: 64 * 1024), let end = head.firstIndex(of: 10),
           let j = (try? JSONSerialization.jsonObject(with: head[..<end])) as? [String: Any] { apply(j, to: &s) }
        let start = max(offset, size > 512 * 1024 ? size - 512 * 1024 : 0)
        try? f.seek(toOffset: start)
        guard let data = try? f.read(upToCount: 512 * 1024) else { return nil }
        var cursor = data.startIndex
        // A bounded tail begins mid-line. An incremental read starts at a known newline boundary.
        if start > offset, let nl = data.firstIndex(of: 10) { cursor = data.index(after: nl) }
        while cursor < data.endIndex, let nl = data[cursor...].firstIndex(of: 10) {
            if let j = (try? JSONSerialization.jsonObject(with: data[cursor..<nl])) as? [String: Any] { apply(j, to: &s) }
            cursor = data.index(after: nl)
        }
        logs[url.path] = (inode, start + UInt64(cursor), s)
        return s
    }

    func refresh(now: Double = Date().timeIntervalSince1970) {
        let fm = FileManager.default
        var sessions: [String: AgentSession] = [:]
        var seen = Set<String>()
        var issues: [String] = []
        for (runner, root) in [("claude", ".claude/projects"), ("codex", ".codex/sessions")] {
            let base = home.appendingPathComponent(root)
            guard fm.fileExists(atPath: base.path) else { continue }
            let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
            guard let walk = fm.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { _, _ in
                issues.append("Cannot read some \(runner) logs"); return true
            }) else { issues.append("Cannot read \(runner) logs"); continue }
            var candidates: [(URL, Double, UInt64)] = []
            for case let url as URL in walk {
                guard url.pathExtension == "jsonl", !url.path.contains("/subagents/"),
                      let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                      let date = v.contentModificationDate, date.timeIntervalSince1970 > now - 86400 else { continue }
                candidates.append((url, date.timeIntervalSince1970, UInt64(v.fileSize ?? 0)))
            }
            for (url, _, size) in candidates.sorted(by: { $0.1 > $1.1 }).prefix(24) {
                seen.insert(url.path)
                let inode = ((try? fm.attributesOfItem(atPath: url.path)[.systemFileNumber]) as? NSNumber)?.uint64Value ?? 0
                if let s = readLog(url, runner: runner, size: size, inode: inode), s.updatedAt > now - 86400 {
                    sessions[runner + ":" + s.id] = s
                }
            }
        }
        logs = logs.filter { seen.contains($0.key) }
        // Log activity cannot erase an explicit Claude lifecycle signal for the same turn.
        let reportRoot = home.appendingPathComponent("Library/Application Support/Plinth/agents")
        for url in ((try? fm.contentsOfDirectory(at: reportRoot, includingPropertiesForKeys: nil)) ?? []).filter({ $0.pathExtension == "json" }).prefix(256) {
            guard let data = try? Data(contentsOf: url), data.count <= 16384,
                  let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let s = Self.report(j, now: now) else { continue }
            let key = s.runner + ":" + s.id
            sessions[key] = Self.merge(report: s, log: sessions[key])
        }
        let ordered = sessions.values.sorted {
            let a = ["waiting", "failed"].contains($0.state) && now - $0.updatedAt <= 120
            let b = ["waiting", "failed"].contains($1.state) && now - $1.updatedAt <= 120
            return a != b ? a : $0.updatedAt > $1.updatedAt
        }
        let payload: [String: Any] = ["sessions": ordered.prefix(48).map { $0.payload(now: now) },
            "recent": ordered.filter { ["completed", "failed", "stopped"].contains($0.state) }
                .sorted { $0.updatedAt > $1.updatedAt }.prefix(8).map { $0.payload(now: now) },
            "updatedAt": now * 1000, "issues": Array(Set(issues)).sorted(), "loading": false]
        lock.lock(); cache = payload; lock.unlock()
    }

    static func merge(report: AgentSession, log: AgentSession?) -> AgentSession {
        guard let log else { return report }
        var merged = report
        if merged.model.isEmpty || log.updatedAt > report.updatedAt {
            if !log.model.isEmpty { merged.model = log.model }
        }
        if log.updatedAt <= report.updatedAt { return merged }
        // UserPromptSubmit can precede the corresponding transcript append by a few milliseconds.
        let tolerance = report.event == "UserPromptSubmit" ? 2.0 : 0
        guard log.runner == "claude", log.lastPromptAt <= report.updatedAt + tolerance else { return log }
        // A cold-start tail can omit the next user prompt: don't carry an old terminal state into an unknown turn.
        guard log.lastPromptAt > 0 || log.updatedAt - report.updatedAt <= 2 else { return log }
        if report.state == "running" { merged.updatedAt = log.updatedAt }
        return merged
    }

    static func report(_ j: [String: Any], now: Double) -> AgentSession? {
        guard let id = j["id"] as? String, !id.isEmpty, id.count <= 200,
              let runner = j["runner"] as? String, ["claude", "codex", "deepseek"].contains(runner),
              let state = j["state"] as? String, ["running", "waiting", "completed", "failed", "stopped"].contains(state),
              let at = j["updatedAt"] as? Double, at.isFinite, at <= now + 60, at > now - 86400 else { return nil }
        func text(_ k: String, _ fallback: String = "") -> String { String((j[k] as? String ?? fallback).prefix(160)) }
        let start = j["startedAt"] as? Double ?? at
        return AgentSession(id: id, runner: runner, model: text("model"), project: (text("project") as NSString).lastPathComponent,
                            task: text("task", "Agent activity"), state: state, source: "report",
                            updatedAt: at, startedAt: start.isFinite ? min(start, at) : at, event: text("event"))
    }
}
