import XCTest
@testable import Plinth

final class AgentMonitorTests: XCTestCase {
    func testLifecycleDoesNotInferCompletionFromAssistantMessages() {
        let m = AgentMonitor()
        var s = AgentSession(id: "test", runner: "codex")
        m.apply(["type": "event_msg", "timestamp": "2026-11-27T12:00:00Z", "payload": ["type": "task_started"]], to: &s)
        XCTAssertEqual(s.state, "running")
        m.apply(["type": "response_item", "payload": ["type": "message", "role": "assistant"]], to: &s)
        XCTAssertEqual(s.state, "running")
        m.apply(["type": "event_msg", "timestamp": "2026-11-27T12:01:00Z", "payload": ["type": "task_complete"]], to: &s)
        XCTAssertEqual(s.state, "completed")
        XCTAssertEqual(s.payload(now: s.updatedAt + 600)["state"] as? String, "completed")
    }

    func testStaleRunningAndWaitingNeverLookLive() {
        for state in ["running", "waiting"] {
            let s = AgentSession(id: "test", runner: "claude", state: state, updatedAt: 100)
            XCTAssertEqual(s.payload(now: 221)["state"] as? String, "stale")
            XCTAssertEqual(s.payload(now: 150)["state"] as? String, state)
        }
    }

    func testClaudeMetadataOmitsConversationAndPaths() {
        var s = AgentSession(id: "test", runner: "claude")
        AgentMonitor().apply(["type": "assistant", "timestamp": "2026-11-27T12:00:00.000Z", "sessionId": "session",
                              "cwd": "/private/secret/project", "message": ["model": "claude-test", "content": "secret prompt"]], to: &s)
        XCTAssertEqual(s.project, "project")
        XCTAssertEqual(s.model, "claude-test")
        XCTAssertEqual(s.state, "observed")
        let text = String(describing: s.payload(now: s.updatedAt))
        XCTAssertFalse(text.contains("secret"))
    }

    func testExplicitClaudeStateSurvivesNewerLogActivity() {
        let log = AgentSession(id: "s", runner: "claude", model: "deepseek-flash", updatedAt: 201, lastPromptAt: 100)
        for state in ["waiting", "completed", "failed"] {
            let report = AgentSession(id: "s", runner: "claude", state: state, source: "report", updatedAt: 200)
            let merged = AgentMonitor.merge(report: report, log: log)
            XCTAssertEqual(merged.state, state)
            XCTAssertEqual(merged.model, "deepseek-flash")
            XCTAssertEqual(merged.updatedAt, 200)
        }
        let running = AgentSession(id: "s", runner: "claude", state: "running", source: "report", updatedAt: 200)
        XCTAssertEqual(AgentMonitor.merge(report: running, log: log).updatedAt, 201)
    }

    func testNewPromptSupersedesOldLifecycleReport() {
        let report = AgentSession(id: "s", runner: "claude", state: "completed", source: "report", updatedAt: 200)
        let nextTurn = AgentSession(id: "s", runner: "claude", updatedAt: 210, lastPromptAt: 205)
        XCTAssertEqual(AgentMonitor.merge(report: report, log: nextTurn).state, "observed")
        let unknownTurn = AgentSession(id: "s", runner: "claude", updatedAt: 210)
        XCTAssertEqual(AgentMonitor.merge(report: report, log: unknownTurn).state, "observed")
        let submitted = AgentSession(id: "s", runner: "claude", state: "running", source: "report", updatedAt: 204.9, event: "UserPromptSubmit")
        XCTAssertEqual(AgentMonitor.merge(report: submitted, log: nextTurn).state, "running")
    }

    func testToolResultsAreNotNewUserPrompts() {
        let m = AgentMonitor()
        var s = AgentSession(id: "s", runner: "claude")
        m.apply(["type": "user", "timestamp": "2026-11-27T12:00:00Z", "message": ["content": "private user prompt"]], to: &s)
        let promptAt = s.lastPromptAt
        XCTAssertGreaterThan(promptAt, 0)
        m.apply(["type": "user", "timestamp": "2026-11-27T12:00:10Z", "message": ["content": [["type": "tool_result", "content": "private tool output"]]]], to: &s)
        XCTAssertEqual(s.lastPromptAt, promptAt)
        XCTAssertFalse(String(describing: s.payload(now: s.updatedAt)).contains("private"))
    }

    func testReportValidation() {
        var j: [String: Any] = ["id": "one", "runner": "deepseek", "state": "waiting", "updatedAt": 100.0, "project": "/secret/repo"]
        XCTAssertEqual(AgentMonitor.report(j, now: 100)?.project, "repo")
        j["updatedAt"] = 99999.0
        XCTAssertNil(AgentMonitor.report(j, now: 100))
        j["updatedAt"] = 100.0; j["state"] = "invented"
        XCTAssertNil(AgentMonitor.report(j, now: 100))
    }

    func testRefreshHandlesPartialLinesAndExplicitReports() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let logs = home.appendingPathComponent(".codex/sessions")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent("test.jsonl")
        let now = Date().timeIntervalSince1970
        let stamp = ISO8601DateFormatter().string(from: Date())
        let head = "{\"type\":\"session_meta\",\"timestamp\":\"\(stamp)\",\"payload\":{\"id\":\"test\",\"cwd\":\"/tmp/repo\"}}\n"
        let start = "{\"type\":\"event_msg\",\"timestamp\":\"\(stamp)\",\"payload\":{\"type\":\"task_started\"}}"
        try Data((head + start).utf8).write(to: file)
        let m = AgentMonitor(home: home)
        m.refresh(now: now)
        XCTAssertEqual((m.snapshot["sessions"] as? [[String: Any]])?.first?["state"] as? String, "observed")
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("\n".utf8)); try handle.close()
        m.refresh(now: now)
        XCTAssertEqual((m.snapshot["sessions"] as? [[String: Any]])?.first?["state"] as? String, "running")
        let reports = home.appendingPathComponent("Library/Application Support/Plinth/agents")
        try FileManager.default.createDirectory(at: reports, withIntermediateDirectories: true)
        let report: [String: Any] = ["id": "test", "runner": "codex", "state": "waiting", "updatedAt": now + 1]
        try JSONSerialization.data(withJSONObject: report).write(to: reports.appendingPathComponent("one.json"))
        m.refresh(now: now + 1)
        let sessions = try XCTUnwrap(m.snapshot["sessions"] as? [[String: Any]])
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions.first?["state"] as? String, "waiting")
    }
}
