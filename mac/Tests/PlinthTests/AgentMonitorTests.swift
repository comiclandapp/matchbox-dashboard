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
