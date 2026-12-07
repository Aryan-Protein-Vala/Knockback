import Foundation
import SQLite3

@main
struct Smoke {
    static func expect(_ passes: Bool, _ message: String) throws {
        if !passes { throw FriendlyError.message(message) }
    }

    static func main() async throws {
        let arguments = CommandLine.arguments
        if arguments.contains("--hardware") {
            let motor = HapticEngine()
            let opened = await motor.probe()
            try expect(opened, "No compatible Force Touch trackpad.")
            let played = await motor.play(AlertProfile(sound: .knock, vibration: .single, strength: 0.4), rhythm: .signature)
            try expect(played, "The trackpad did not accept a knock.")
            motor.close()
            print("Force Touch accepted the reference knock.")
            return
        }
        try checkRhythms()
        try checkAlarms()
        try await checkNotifications(in: URL(fileURLWithPath: arguments[2], isDirectory: true))
        try await checkRelay(try PartnerRelay.endpoint(arguments[1]))
        print("Passed rhythm validation, daily alarms, read-only notification polling, and encrypted knocks in both directions.")
    }

    static func checkRhythms() throws {
        try expect(Rhythm([]) == nil && Rhythm([1, 50]) == nil && Rhythm([0, 30]) == nil, "Invalid tap timing was accepted.")
        try expect(Rhythm([0, 8_001]) == nil && Rhythm([0, Int.max, 4]) == nil, "A rhythm exceeded its duration bounds.")
        let rhythm = Rhythm([0, 117, 553, 1_233])!
        let encoded = try JSONEncoder().encode(rhythm)
        let decoded = try JSONDecoder().decode(Rhythm.self, from: encoded)
        try expect(rhythm == decoded, "The tap timing changed during serialization.")
    }

    static func checkAlarms() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 8))!
        let alarm = Alarm(title: "Daily practice", date: date, daily: true)
        let next = alarm.nextDate(after: date, calendar: calendar)!
        try expect(calendar.component(.hour, from: next) == 8 && next.timeIntervalSince(date) == 23 * 3_600,
                   "A daily alarm drifted across a daylight-saving change.")

        let midnight = AlarmClockTime(hour: 0, minute: 0)
        let noon = AlarmClockTime(hour: 12, minute: 0)
        let normalDay = calendar.startOfDay(for: date)
        try expect(midnight.on(normalDay, calendar: calendar) == normalDay,
                   "Selecting 12 AM missed the selected day.")
        try expect(noon.on(normalDay, calendar: calendar) == normalDay.addingTimeInterval(12 * 3_600),
                   "Selecting 12 PM did not schedule at noon.")

        let early = AlarmClockTime(hour: 2, minute: 30)
        let springDay = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        let adjusted = early.on(springDay, calendar: calendar)!
        try expect(calendar.component(.hour, from: adjusted) == 3,
                   "An unavailable time did not advance to the next valid hour on the selected day.")
        let recurring = Alarm(title: "Morning alarm", date: adjusted, daily: true,
                              dailyHour: early.hour, dailyMinute: early.minute)
        let following = recurring.nextDate(after: adjusted, calendar: calendar)!
        try expect(AlarmClockTime(at: following, calendar: calendar) == early,
                   "A daily alarm lost the time selected on the wheels.")
    }

    static func checkNotifications(in folder: URL) async throws {
        let path = folder.appendingPathComponent("db")
        var db: OpaquePointer?
        guard sqlite3_open(path.path, &db) == SQLITE_OK, let db else {
            throw FriendlyError.message("Could not create the synthetic notification database.")
        }
        defer { sqlite3_close(db) }
        func exec(_ sql: String) throws {
            try expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "SQLite fixture error.")
        }

        try exec("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT);
            CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INTEGER, delivered_date REAL);
            INSERT INTO app VALUES (1, 'dev.knockback.fixture');
            INSERT INTO record VALUES (1, 1, 120), (2, 1, 120), (3, 1, 130);
            """)
        let observed = try NotificationStore.query(path, since: 115, through: 122)
        try expect(observed.map(\.recordID) == [1, 2], "Recent notifications with identical times were missed.")
        let watcher = NotificationStore()
        watcher.configure(bookmark: try NotificationStore.makeBookmark(for: folder))
        try await Task.sleep(nanoseconds: 60_000_000)
        let now = Date().timeIntervalSinceReferenceDate
        try exec("INSERT INTO record VALUES (4, 1, \(now)), (5, 1, \(now + 60));")
        let first = try await watcher.poll()
        let second = try await watcher.poll()
        try expect(first.map(\.recordID) == [4] && second.isEmpty, "The watch replayed a seen or future notification.")
    }

    static func checkRelay(_ endpoint: URL) async throws {
        let relay = PartnerRelay()
        try await relay.check(endpoint)
        let invite = RelayInvite(relay: endpoint)
        let decoded = try RelayInvite.parse(invite.code())
        try expect(decoded.id == invite.id && decoded.secret == invite.secret, "Invite did not round-trip.")
        let alice = Contact(id: invite.id, name: "Bob", relay: endpoint, secret: invite.secret, inviting: true)
        let bob = Contact(id: decoded.id, name: "Alice", relay: decoded.relay, secret: decoded.secret, inviting: false)
        let outsider = Contact(id: invite.id, name: "Outsider", relay: endpoint,
                               secret: Data(repeating: 0, count: 32), inviting: false)
        let rhythm = Rhythm([0, 153, 460, 1_107])!
        let id = UUID()
        let date = Date()
        try await relay.send(rhythm, to: alice, id: id, date: date)
        try await relay.send(rhythm, to: alice, id: id, date: date)
        let knocks = try await relay.receive(for: bob)
        try expect(knocks.count == 1, "An upload retry duplicated the knock.")
        let envelope = knocks[0]
        try expect(relay.open(envelope, from: bob)?.rhythm == rhythm, "Tap spacing changed in transit.")
        try expect(relay.open(envelope, from: outsider) == nil && relay.open(envelope, from: alice) == nil,
                   "The knock opened with the wrong direction or invite.")
        try expect(relay.open(SealedKnock(id: UUID(), sealed: envelope.sealed), from: bob) == nil,
                   "The knock opened after the identifier was changed.")
        try await relay.acknowledge(envelope, from: bob)
        let drained = try await relay.receive(for: bob)
        try expect(drained.isEmpty, "The relay kept an acknowledged knock.")

        let answer = Rhythm([0, 97, 208])!
        try await relay.send(answer, to: bob, id: UUID(), date: Date())
        let reply = try await relay.receive(for: alice)
        try expect(reply.count == 1 && relay.open(reply[0], from: alice)?.rhythm == answer, "The response did not reach the inviter.")
        try await relay.acknowledge(reply[0], from: alice)
    }
}
