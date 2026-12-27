import Foundation

struct BoardTask: Codable {
    let id: String
    let title: String
    let platform: String
    let owner: String
    let branch: String
    let status: String
    let notes: String
    // Earliest start for a paused or not-yet-started task, and why it waits.
    let startAfter: String?
    let hold: String?

    static func bucket(_ status: String) -> String {
        let s = status.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return ["merged": "done", "complete": "done", "completed": "done", "deferred": "postponed",
                "paused": "postponed", "backlog": "todo", "ready": "next", "in progress": "doing"][s] ?? s
    }
    var payload: [String: Any] {
        ["id": id, "title": String(title.prefix(250)), "platform": platform, "owner": owner,
         "branch": branch, "status": Self.bucket(status), "notes": String(notes.prefix(1800)),
         "startAfter": startAfter ?? "", "hold": hold ?? ""]
    }
}

struct BoardData: Decodable {
    let updated: String
    let cards: [BoardTask]
    let source: String
    let revision: String?

    /// The full board (every card with its notes) passed 4 MiB on 2026-12-22 at ~1,150 cards and keeps growing.
    /// Only active cards reach the tablet, so this only bounds what the Mac parses.
    static let maxBytes = 32 * 1024 * 1024

    static func decode(_ data: Data) throws -> BoardData {
        guard data.count <= maxBytes else { throw BoardError.tooLarge }
        let value = try JSONDecoder().decode(Self.self, from: data)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: value.updated) ?? ISO8601DateFormatter().date(from: value.updated)
        guard !value.cards.isEmpty, value.cards.count <= 5000, date != nil,
              Set(value.cards.map(\.id)).count == value.cards.count,
              value.cards.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty }) else { throw BoardError.invalid }
        return value
    }
    var payload: [String: Any] {
        let counts = Dictionary(grouping: cards, by: { BoardTask.bucket($0.status) }).mapValues(\.count)
        // Done/deployed history stays on the full board, keeping the tablet payload small.
        let active = cards.filter { !["done", "deployed"].contains(BoardTask.bucket($0.status)) }
        return ["cards": active.map(\.payload), "counts": counts, "total": cards.count,
                "updated": updated, "source": source, "revision": revision ?? ""]
    }
}

enum BoardError: Error { case invalid, tooLarge }

/// Fetches the authenticated canonical board on the Mac. No credential reaches the web API or WebView.
final class TaskBoard: NSObject, URLSessionTaskDelegate {
    static let shared = TaskBoard()
    private let queue = DispatchQueue(label: "plinth.taskboard", qos: .utility)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var busy = false
    private var etag: String?
    private var cache: [String: Any] = ["loading": true, "cards": [], "counts": [:]]
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    // Credentials from the board's existing login file are sent only to this fixed loopback origin.
    // The tunnel serves the board on the Mac, so the board login never leaves the machine and
    // Cloudflare Access in front of the public host never sees it. Redirects are refused below.
    private let endpoint = URL(string: "http://127.0.0.1:8094/data.json")!

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 60)
        t.setEventHandler { [weak self] in self?.poll() }; t.resume(); timer = t
        NotificationCenter.default.addObserver(forName: .plinthConfigChanged, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { [weak self] in self?.poll() }
        }
    }
    var snapshot: [String: Any] {
        lock.lock(); defer { lock.unlock() }; return cache
    }
    private func fail(_ message: String) {
        lock.lock(); cache["error"] = message; cache["loading"] = false; cache["checkedAt"] = Date().timeIntervalSince1970 * 1000; lock.unlock()
    }

    /// Header of the board login inside the shared ~/.comicland/credentials.txt (one file holds every login since 2026-12-25).
    static let boardSection = "# === board NAS login ==="
    static let maxCredentialBytes = 256 * 1024

    /// Reads the board login from the `boardSection` section of a sectioned credentials file, so other accounts' logins
    /// are never sent to the board whatever their order. A sectioned file without that section yields nil rather than a
    /// guess; a plain file with no `# === ` headers (the old single-login file) uses its first Username/Password pair.
    static func credentials(at path: String) -> (String, String)? {
        let expanded = (path as NSString).expandingTildeInPath
        guard let handle = FileHandle(forReadingAtPath: expanded) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxCredentialBytes + 1), data.count <= maxCredentialBytes,
              let content = String(data: data, encoding: .utf8) else { return nil }
        let all = content.components(separatedBy: .newlines)
        let isHeader = { (line: String) in line.hasPrefix("# === ") }
        var lines = all[...]
        if let start = all.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == boardSection }) {
            let body = all[(start + 1)...]
            lines = body[..<(body.firstIndex(where: isHeader) ?? body.endIndex)]
        } else if all.contains(where: isHeader) {
            return nil
        }
        guard let user = lines.first(where: { $0.hasPrefix("Username: ") })?.dropFirst(10), !user.isEmpty,
              let password = lines.first(where: { $0.hasPrefix("Password: ") })?.dropFirst(10), !password.isEmpty else { return nil }
        return (String(user), String(password))
    }

    private func poll() {
        guard ConfigStore.shared.bool("board.enabled", false), !busy else { return }
        let path = ConfigStore.shared.string("board.credentialsFile", "")
        guard let (user, password) = Self.credentials(at: path) else { fail("Board login file unavailable. Configure it in the manager on your Mac."); return }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Basic " + Data("\(user):\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        busy = true
        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            self.queue.async {
                self.busy = false
                guard error == nil, let http = response as? HTTPURLResponse else { self.fail("Board refresh failed. Showing the last loaded tasks."); return }
                let now = Date().timeIntervalSince1970 * 1000
                if http.statusCode == 304 {
                    self.lock.lock(); self.cache.removeValue(forKey: "error"); self.cache["checkedAt"] = now; self.lock.unlock(); return
                }
                guard http.statusCode == 200 else { self.fail("Board refresh failed (HTTP \(http.statusCode)). Showing the last loaded tasks."); return }
                guard let data else { self.fail("Board returned invalid data. Showing the last loaded tasks."); return }
                let board: BoardData
                do { board = try BoardData.decode(data) } catch BoardError.tooLarge {
                    self.fail("Board data is too large (\(data.count / 1_048_576) MB). Showing the last loaded tasks."); return
                } catch { self.fail("Board returned invalid data. Showing the last loaded tasks."); return }
                var result = board.payload; result["checkedAt"] = now; result["loading"] = false
                self.etag = http.value(forHTTPHeaderField: "ETag")
                self.lock.lock(); self.cache = result; self.lock.unlock()
            }
        }.resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Never forward board authentication through a redirect.
        completionHandler(nil)
    }
}
