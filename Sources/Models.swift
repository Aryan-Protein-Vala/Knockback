import Foundation

enum AlertKind: String, Codable, CaseIterable, Identifiable {
    case notification = "Notifications"
    case alarm = "Alarms"
    case peer = "People"
    var id: String { rawValue }
}

enum SoundEffect: String, Codable, CaseIterable, Identifiable {
    case off = "None"
    case knock = "Wood knock"
    case droid = "Droid chirp"
    case coin = "Arcade coin"
    case sonar = "Sonar"
    case glass = "Glass chord"
    var id: String { rawValue }
}

enum VibrationEffect: String, Codable, CaseIterable, Identifiable {
    case off = "None"
    case single = "Single"
    case double = "Double"
    case heartbeat = "Heartbeat"
    case triplet = "Triplet"
    case rumble = "Rumble"
    var id: String { rawValue }
}

struct AlertProfile: Codable, Equatable {
    var sound: SoundEffect
    var vibration: VibrationEffect
    var strength: Double

    static let notification = Self(sound: .knock, vibration: .double, strength: 0.52)
    static let alarm = Self(sound: .droid, vibration: .heartbeat, strength: 0.72)
    static let peer = Self(sound: .knock, vibration: .single, strength: 0.63)
}

struct Rhythm: Codable, Equatable {
    static let maximumTaps = 24
    static let maximumLength = 8_000
    static let minimumGap = 35
    static let signature = Rhythm([0, 130, 440, 610])!
    let offsets: [Int]

    init?(_ offsets: [Int]) {
        guard offsets.first == 0, offsets.count <= Self.maximumTaps,
              offsets.allSatisfy({ (0...Self.maximumLength).contains($0) }),
              zip(offsets, offsets.dropFirst()).allSatisfy({ $0 >= 0 && $1 >= $0 + Self.minimumGap })
        else { return nil }
        self.offsets = offsets
    }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        guard let rhythm = Self(try value.decode([Int].self)) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid knock timing.")
        }
        self = rhythm
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(offsets)
    }
}

struct AlarmClockTime: Equatable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    init(at date: Date, calendar: Calendar = .current) {
        hour = calendar.component(.hour, from: date)
        minute = calendar.component(.minute, from: date)
    }

    var components: DateComponents { DateComponents(hour: hour, minute: minute, second: 0) }

    func next(after date: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    func on(_ day: Date, calendar: Calendar = .current) -> Date? {
        let midnight = calendar.startOfDay(for: day)
        guard let date = next(after: midnight.addingTimeInterval(-1), calendar: calendar),
              calendar.isDate(date, inSameDayAs: day) else { return nil }
        return date
    }
}

struct Alarm: Codable, Identifiable {
    var id = UUID()
    var title: String
    var date: Date
    var daily = false
    var origin: UUID? = nil
    var dailyHour: Int? = nil
    var dailyMinute: Int? = nil

    func matchingTime(in calendar: Calendar = .current) -> DateComponents {
        if let dailyHour, let dailyMinute {
            return DateComponents(hour: dailyHour, minute: dailyMinute, second: 0)
        }
        return calendar.dateComponents([.hour, .minute, .second], from: date)
    }

    func nextDate(after now: Date, calendar: Calendar = .current) -> Date? {
        guard daily else { return nil }
        let time = matchingTime(in: calendar)
        return calendar.nextDate(after: now, matching: time, matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }
}

struct AppRule: Codable, Equatable {
    var muted = false
    var profile: AlertProfile?
}

struct Activity: Identifiable {
    let id = UUID()
    let kind: AlertKind
    let label: String
    let date = Date()
}

struct Preferences: Codable {
    var notification = AlertProfile.notification
    var alarm = AlertProfile.alarm
    var peer = AlertProfile.peer
    var appRules: [String: AppRule] = [:]
    var knownApps: [String] = []
    var watchNotifications = false
    var notificationFolder: Data?
    var tapToSnooze = true
    var nativeAlarmSound = false
    var snoozeMinutes = 5
    var alarms: [Alarm] = []
    var contacts: [Contact] = []
    var inbox: [KnockEntry] = []
    var seenKnocks: [UUID: Date] = [:]
}

struct Contact: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    let relay: URL
    let secret: Data
    let inviting: Bool
}

struct KnockEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let contactID: UUID
    let rhythm: Rhythm
    let date: Date
    let incoming: Bool
}

enum FriendlyError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let detail): detail }
    }
}
