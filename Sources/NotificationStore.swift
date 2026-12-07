import Darwin
import Foundation
import SQLite3

struct DeliveredNotice: Hashable {
    let recordID: Int64
    let bundleID: String
    let deliveredAt: Double
}

final class NotificationStore: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.knockback.notifications", qos: .utility)
    private var bookmark: Data?
    private var startedAt = Date().timeIntervalSinceReferenceDate
    private var seen: Set<DeliveredNotice> = []

    static var defaultDirectory: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 15 {
            return home.appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2", isDirectory: true)
        }
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        if confstr(_CS_DARWIN_USER_DIR, &path, path.count) > 0 {
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
                .appendingPathComponent("com.apple.notificationcenter/db2", isDirectory: true)
        }
        return home.appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2", isDirectory: true)
    }

    static func makeBookmark(for folder: URL) throws -> Data {
        guard folder.lastPathComponent == "db2" else {
            throw FriendlyError.message("Choose the Notification Center db2 folder.")
        }
        return try (try? folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]))
            ?? folder.bookmarkData(options: .minimalBookmark)
    }

    func configure(bookmark: Data?) {
        queue.async {
            self.bookmark = bookmark
            self.startedAt = Date().timeIntervalSinceReferenceDate
            self.seen.removeAll()
        }
    }

    func poll() async throws -> [DeliveredNotice] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try self.read() }) }
        }
    }

    private func read() throws -> [DeliveredNotice] {
        let folder: URL
        if let bookmark {
            var stale = false
            folder = try (try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale))
                ?? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], bookmarkDataIsStale: &stale)
            if stale { throw FriendlyError.message("Choose the Notification Center folder again.") }
        } else {
            folder = Self.defaultDirectory
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        let now = Date().timeIntervalSinceReferenceDate
        if now < startedAt { startedAt = now }
        let lowerBound = max(startedAt, now - 15)
        let notices = try Self.query(folder.appendingPathComponent("db"), since: lowerBound, through: now)
        seen = seen.filter { $0.deliveredAt >= lowerBound }
        return notices.filter { seen.insert($0).inserted }
    }

    static func query(_ path: URL, since: Double, through: Double) throws -> [DeliveredNotice] {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(path.path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
              let database else {
            throw FriendlyError.message("Notification Center is unreadable. Choose its folder, or allow Knockback in Full Disk Access.")
        }
        sqlite3_busy_timeout(database, 180)
        let sql = """
            SELECT r.rec_id, a.identifier, r.delivered_date
            FROM record r JOIN app a ON a.app_id = r.app_id
            WHERE r.delivered_date >= ?1 AND r.delivered_date <= ?2
            ORDER BY r.delivered_date ASC, r.rec_id ASC
            """
        var cursor: OpaquePointer?
        defer { sqlite3_finalize(cursor) }
        guard sqlite3_prepare_v2(database, sql, -1, &cursor, nil) == SQLITE_OK, let cursor else {
            if sqlite3_errcode(database) == SQLITE_AUTH || sqlite3_errcode(database) == SQLITE_IOERR ||
                sqlite3_errcode(database) == SQLITE_CANTOPEN {
                throw FriendlyError.message("Allow Knockback to read Notification Center and its journal.")
            }
            throw FriendlyError.message("Notification Center could not be read: \(String(cString: sqlite3_errmsg(database))).")
        }
        sqlite3_bind_double(cursor, 1, since)
        sqlite3_bind_double(cursor, 2, through)
        var notices: [DeliveredNotice] = []
        while true {
            let result = sqlite3_step(cursor)
            if result == SQLITE_DONE { return notices }
            guard result == SQLITE_ROW else {
                throw FriendlyError.message("Notification Center is temporarily unavailable.")
            }
            guard let identifier = sqlite3_column_text(cursor, 1) else { continue }
            notices.append(DeliveredNotice(recordID: sqlite3_column_int64(cursor, 0),
                                           bundleID: String(cString: identifier),
                                           deliveredAt: sqlite3_column_double(cursor, 2)))
        }
    }
}
