import XCTest
@testable import Plinth

final class TaskBoardTests: XCTestCase {
    func export(_ cards: [[String: String]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["updated": "2026-11-27T12:00:00Z", "source": "nas", "revision": "test", "cards": cards])
    }
    func card(_ id: String, _ status: String) -> [String: String] {
        ["id": id, "title": "Task \(id)", "status": status, "platform": "iOS", "owner": "claude-ios", "branch": "work", "notes": String(repeating: "n", count: 2000)]
    }
    func testOnlyActiveTasksAreSentButCountsIncludeHistory() throws {
        let board = try BoardData.decode(export([card("1", "doing"), card("2", "merged"), card("3", "blocked"), card("4", "deployed")]))
        let p = board.payload
        XCTAssertEqual(p["total"] as? Int, 4)
        XCTAssertEqual((p["counts"] as? [String: Int])?["done"], 1)
        let active = try XCTUnwrap(p["cards"] as? [[String: Any]])
        XCTAssertEqual(active.count, 2)
        XCTAssertEqual((active.first?["notes"] as? String)?.count, 1800)
    }
    func testInvalidOrDuplicateExportIsRejected() throws {
        XCTAssertThrowsError(try BoardData.decode(export([])))
        XCTAssertThrowsError(try BoardData.decode(export([card("1", "doing"), card("1", "blocked")])))
        XCTAssertThrowsError(try BoardData.decode(Data("{\"cards\":[]}".utf8)))
    }
    func testStatusAliasesMatchTheBoardWebsite() {
        XCTAssertEqual(BoardTask.bucket("in progress"), "doing")
        XCTAssertEqual(BoardTask.bucket("completed"), "done")
        XCTAssertEqual(BoardTask.bucket("ready"), "next")
        XCTAssertEqual(BoardTask.bucket("deferred"), "postponed")
    }
    func testCredentialsReadOnlyExpectedLabelsAndNeverEnterPayload() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("Board login\nUsername: test-user\nPassword: test-secret\n".utf8).write(to: file)
        XCTAssertEqual(TaskBoard.credentials(at: file.path)?.0, "test-user")
        XCTAssertEqual(TaskBoard.credentials(at: file.path)?.1, "test-secret")
        let payload = try BoardData.decode(export([card("1", "doing")])).payload
        XCTAssertFalse(String(describing: payload).contains("test-secret"))
        try Data("Username: missing-password\n".utf8).write(to: file)
        XCTAssertNil(TaskBoard.credentials(at: file.path))
    }
}
