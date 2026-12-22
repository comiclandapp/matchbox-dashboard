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
    func testScheduleFieldsAreOptionalAndReachThePayload() throws {
        var scheduled = card("5", "doing")
        scheduled["startAfter"] = "2026-11-28T18:50:00Z"
        scheduled["hold"] = "codex credits"
        let payload = try BoardData.decode(export([scheduled])).payload
        let active = try XCTUnwrap(payload["cards"] as? [[String: Any]])
        XCTAssertEqual(active.first?["startAfter"] as? String, "2026-11-28T18:50:00Z")
        XCTAssertEqual(active.first?["hold"] as? String, "codex credits")
        // A board generated before the columns existed still decodes.
        let old = try BoardData.decode(export([card("6", "doing")])).payload
        let oldCards = try XCTUnwrap(old["cards"] as? [[String: Any]])
        XCTAssertEqual(oldCards.first?["startAfter"] as? String, "")
        XCTAssertEqual(oldCards.first?["hold"] as? String, "")
    }
    func testInvalidOrDuplicateExportIsRejected() throws {
        XCTAssertThrowsError(try BoardData.decode(export([])))
        XCTAssertThrowsError(try BoardData.decode(export([card("1", "doing"), card("1", "blocked")])))
        XCTAssertThrowsError(try BoardData.decode(Data("{\"cards\":[]}".utf8)))
    }
    func testBoardOverFourMegabytesStillDecodes() throws {
        // 2,200 cards with 2 KB notes is ~4.8 MB, past the old 4 MiB cap the live board outgrew.
        let data = try export((1...2200).map { card(String($0), "todo") })
        XCTAssertGreaterThan(data.count, 4 * 1024 * 1024)
        XCTAssertEqual(try BoardData.decode(data).cards.count, 2200)
    }
    func testOversizedBoardIsRejectedAsTooLarge() {
        XCTAssertThrowsError(try BoardData.decode(Data(count: BoardData.maxBytes + 1))) { error in
            guard case BoardError.tooLarge = error else { return XCTFail("expected tooLarge, got \(error)") }
        }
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
