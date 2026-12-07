import AppKit
import Foundation
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    enum Section: String, CaseIterable {
        case alerts = "Alerts"
        case alarms = "Alarms"
        case people = "People"

        var icon: String {
            switch self {
            case .alerts: "waveform"
            case .alarms: "clock"
            case .people: "person.2"
            }
        }
    }

    struct Ringing {
        let alarm: Alarm
        let until: Date
    }

    private struct Feedback {
        let profile: AlertProfile
        let rhythm: Rhythm?
        let kind: AlertKind?
    }

    @Published var section: Section = .alerts
    @Published private(set) var preferences = Preferences()
    @Published private(set) var activity: [Activity] = []
    @Published private(set) var hardwareAvailable = false
    @Published private(set) var watcherStatus = "Off"
    @Published private(set) var relayStatus = ""
    @Published private(set) var recording = false
    @Published private(set) var tapOffsets: [Int] = []
    @Published private(set) var ringing: Ringing?
    @Published private(set) var isSending = false
    @Published private(set) var nativeEnabled = false
    @Published private(set) var loginEnabled = false
    @Published private(set) var status = ""
    @Published var selectedContact: UUID?
    @Published var paused = false {
        didSet {
            if paused {
                feedback.removeAll { $0.kind != nil }
                motor.cancel()
            }
        }
    }

    let appID = "dev.knockback.mac"
    private let motor = HapticEngine()
    private let watcher = NotificationStore()
    private let relay = PartnerRelay()
    private let native = NativeAlarms()
    private let storageURL: URL
    private var timers: [Timer] = []
    private var reading = false
    private var checkingPeers = false
    private var feedback: [Feedback] = []
    private var playing = false
    private var watchGeneration = 0
    private var captureGeneration = 0
    private var captureTimer: Timer?
    private var recordStart: UInt64?
    private var acceptRawTapsAfter: UInt64 = 0
    private var nextAlarmPulse = Date.distantFuture
    private var firstSnoozeTap: UInt64?
    private var nativeRevision: [UUID: UUID] = [:]
    private var failedSend: KnockEntry?
    private var observers: [NSObjectProtocol] = []
    private var lastAppLabels: [String: String] = [:]

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Knockback", isDirectory: true)
        storageURL = directory.appendingPathComponent("state.json")
        do {
            let data = try Data(contentsOf: storageURL)
            preferences = try JSONDecoder().decode(Preferences.self, from: data)
        } catch {
            if (error as NSError).code != NSFileReadNoSuchFileError {
                status = "Saved settings could not be loaded. Check Application Support/Knockback."
            }
        }
        selectedContact = preferences.contacts.first?.id
        configureWatcher()
        native.action = { [weak self] action, id, title in
            Task { @MainActor in self?.respondToAlarm(action, id: id, title: title) }
        }
        loginEnabled = SMAppService.mainApp.status == .enabled
        scheduleTimer(every: 0.5) { $0.checkAlarms() }
        scheduleTimer(every: 1.0) { $0.checkNotifications() }
        scheduleTimer(every: 2.5) { $0.checkPeers() }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.motor.close() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.hardwareAvailable = await self.motor.probe()
                self.checkAlarms()
                self.checkPeers()
            }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.refreshNative()
                self.loginEnabled = SMAppService.mainApp.status == .enabled
            }
        })
        Task {
            hardwareAvailable = await motor.probe()
            await refreshNative()
            checkAlarms()
            checkNotifications()
            checkPeers()
        }
    }

    private func scheduleTimer(every seconds: TimeInterval, _ action: @escaping @MainActor (AppModel) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        timer.tolerance = seconds < 0.1 ? 0.005 : 0.12
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    @discardableResult
    private func persist() -> Bool {
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(preferences).write(to: storageURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
            return true
        } catch {
            status = "Couldn’t save Knockback’s settings. \(error.localizedDescription)"
            return false
        }
    }

    func profile(_ kind: AlertKind) -> AlertProfile {
        switch kind {
        case .notification: preferences.notification
        case .alarm: preferences.alarm
        case .peer: preferences.peer
        }
    }

    func updateProfile(_ profile: AlertProfile, for kind: AlertKind) {
        switch kind {
        case .notification: preferences.notification = profile
        case .alarm: preferences.alarm = profile
        case .peer: preferences.peer = profile
        }
        persist()
    }

    func rule(for id: String) -> AppRule { preferences.appRules[id] ?? AppRule() }

    func updateRule(_ rule: AppRule, for id: String) {
        preferences.appRules[id] = rule
        persist()
    }

    func name(for bundleID: String) -> String {
        if let name = lastAppLabels[bundleID] { return name }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let name = app.map { FileManager.default.displayName(atPath: $0.deletingPathExtension().path) }
            ?? bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        lastAppLabels[bundleID] = name
        return name
    }

    func allowNotifications(_ enabled: Bool) {
        preferences.watchNotifications = enabled
        persist()
        configureWatcher()
        checkNotifications()
    }

    func chooseNotificationFolder() {
        let panel = NSOpenPanel()
        panel.title = "Allow Knockback to read Notification Center"
        panel.message = "Select the db2 folder shown below."
        panel.directoryURL = NotificationStore.defaultDirectory
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "Choose folder"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            preferences.notificationFolder = try NotificationStore.makeBookmark(for: folder)
            allowNotifications(true)
        } catch { status = error.localizedDescription }
    }

    func clearNotificationFolder() {
        preferences.notificationFolder = nil
        persist()
        configureWatcher()
        checkNotifications()
    }

    func openSystemSettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func configureWatcher() {
        watchGeneration += 1
        watcher.configure(bookmark: preferences.notificationFolder)
        watcherStatus = preferences.watchNotifications ? "Connecting…" : "Off"
    }

    private func checkNotifications() {
        guard preferences.watchNotifications, !reading else { return }
        reading = true
        let generation = watchGeneration
        Task {
            defer { reading = false }
            do {
                let notices = try await watcher.poll()
                guard generation == watchGeneration else { return }
                if watcherStatus != "Listening" { watcherStatus = "Listening" }
                var sounded: Set<String> = []
                for notice in notices where notice.bundleID != appID {
                    if !preferences.knownApps.contains(notice.bundleID) {
                        preferences.knownApps.append(notice.bundleID)
                        persist()
                    }
                    let rule = rule(for: notice.bundleID)
                    guard !rule.muted, !paused else { continue }
                    let play = sounded.insert(notice.bundleID).inserted
                    addActivity(.notification, name(for: notice.bundleID))
                    if play { enqueue(Feedback(profile: rule.profile ?? profile(.notification), rhythm: nil, kind: .notification)) }
                }
            } catch {
                if generation == watchGeneration, watcherStatus != error.localizedDescription {
                    watcherStatus = error.localizedDescription
                }
            }
        }
    }

    func addActivity(_ kind: AlertKind, _ label: String) {
        activity.insert(Activity(kind: kind, label: label), at: 0)
        if activity.count > 25 { activity.removeLast() }
    }

    func preview(_ profile: AlertProfile, rhythm: Rhythm? = nil) {
        if recording { stopRecording() }
        feedback.removeAll { $0.kind == nil }
        enqueue(Feedback(profile: profile, rhythm: rhythm, kind: nil))
    }

    func testNotification() {
        addActivity(.notification, "Test notification")
        preview(profile(.notification))
    }

    private func enqueue(_ item: Feedback) {
        guard !paused || item.kind == nil else { return }
        if item.kind == .alarm {
            feedback.insert(item, at: 0)
            if playing { motor.cancel() }
        } else if feedback.count < 12 {
            feedback.append(item)
        }
        playFeedback()
    }

    private func playFeedback() {
        guard !playing, let first = feedback.first, !recording || first.kind == .alarm else { return }
        playing = true
        Task {
            defer { playing = false }
            while let first = feedback.first, !recording || first.kind == .alarm {
                let next = feedback.removeFirst()
                let success = await motor.play(next.profile, rhythm: next.rhythm)
                if next.profile.strength > 0 && (next.profile.sound != .off || next.profile.vibration != .off) {
                    hardwareAvailable = success
                    if !success, next.kind == nil {
                        status = "No Force Touch output. Connect a compatible trackpad and try again."
                    }
                }
            }
        }
    }

    private func refreshNative() async {
        let enabled = await native.enabled()
        if enabled && !nativeEnabled {
            for alarm in preferences.alarms where alarm.date > Date() || alarm.daily { scheduleNative(alarm) }
        }
        if nativeEnabled != enabled { nativeEnabled = enabled }
    }

    func requestNativeAlerts() {
        Task {
            do {
                nativeEnabled = try await native.authorize()
                if nativeEnabled {
                    for alarm in preferences.alarms { scheduleNative(alarm) }
                } else {
                    status = "Allow Knockback banners in System Settings → Notifications."
                }
            } catch { status = error.localizedDescription }
        }
    }

    func setNativeSound(_ enabled: Bool) {
        preferences.nativeAlarmSound = enabled
        persist()
        for alarm in preferences.alarms { scheduleNative(alarm) }
    }

    func setTapToSnooze(_ enabled: Bool) {
        preferences.tapToSnooze = enabled
        persist()
        refreshCapture()
    }

    func setSnooze(minutes: Int) {
        preferences.snoozeMinutes = minutes
        persist()
    }

    func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginEnabled = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval { status = "Allow Knockback in Login Items in System Settings." }
        } catch { status = error.localizedDescription }
    }

    func addAlarm(title: String, at date: Date, daily: Bool = false, origin: UUID? = nil,
                  dailyTime: AlarmClockTime? = nil) {
        guard date > Date() else {
            status = "Choose an alarm time in the future."
            return
        }
        let cleaned = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(70))
        let time = dailyTime ?? AlarmClockTime(at: date)
        let alarm = Alarm(title: cleaned.isEmpty ? "Alarm" : cleaned, date: date, daily: daily, origin: origin,
                          dailyHour: daily ? time.hour : nil, dailyMinute: daily ? time.minute : nil)
        preferences.alarms.append(alarm)
        guard persist() else {
            preferences.alarms.removeAll { $0.id == alarm.id }
            return
        }
        scheduleNative(alarm)
        status = ""
    }

    func deleteAlarm(_ id: UUID) {
        let removed = preferences.alarms.filter { $0.id == id || $0.origin == id }
        preferences.alarms.removeAll { $0.id == id || $0.origin == id }
        for alarm in removed {
            nativeRevision[alarm.id] = nil
            native.cancel(alarm.id)
        }
        native.cancel(id)
        persist()
    }

    private func scheduleNative(_ alarm: Alarm) {
        let revision = UUID()
        nativeRevision[alarm.id] = revision
        let withSound = preferences.nativeAlarmSound
        Task {
            guard await native.enabled(), nativeRevision[alarm.id] == revision else { return }
            do {
                try await native.schedule(alarm, withSound: withSound)
                if !preferences.alarms.contains(where: { $0.id == alarm.id }), alarm.date > Date() {
                    native.cancel(alarm.id)
                }
            } catch {
                if nativeRevision[alarm.id] == revision { status = "Couldn’t schedule the macOS alarm banner. \(error.localizedDescription)" }
            }
        }
    }

    private func checkAlarms() {
        let now = Date()
        let due = preferences.alarms.filter { $0.date <= now }.sorted { $0.date < $1.date }
        guard !due.isEmpty else {
            if let ringing, now < ringing.until, now >= nextAlarmPulse {
                nextAlarmPulse = now.addingTimeInterval(2.8)
                enqueue(Feedback(profile: profile(.alarm), rhythm: nil, kind: .alarm))
            }
            return
        }
        let dueIDs = Set(due.map(\.id))
        preferences.alarms.removeAll { dueIDs.contains($0.id) }
        for var alarm in due {
            if let next = alarm.nextDate(after: now) {
                alarm.date = next
                preferences.alarms.append(alarm)
            } else { nativeRevision[alarm.id] = nil }
        }
        persist()
        for alarm in due where !alarm.daily || now.timeIntervalSince(alarm.date) < 900 {
            addActivity(.alarm, alarm.title)
            ringing = Ringing(alarm: alarm, until: now.addingTimeInterval(15))
            nextAlarmPulse = now.addingTimeInterval(2.8)
            firstSnoozeTap = nil
            enqueue(Feedback(profile: profile(.alarm), rhythm: nil, kind: .alarm))
        }
        refreshCapture()
    }

    func respondToAlarm(_ action: String, id: UUID, title: String) {
        if action == "SNOOZE" {
            let current = ringing?.alarm.id == id ? ringing?.alarm : nil
            let alarm = current ?? preferences.alarms.first { $0.id == id && $0.date <= Date() }
                ?? Alarm(id: id, title: title, date: .now)
            snooze(alarm)
        } else if action == "DISMISS" {
            if ringing?.alarm.id == id { dismissAlarm() }
            native.clearDelivered(id)
        } else {
            section = .alarms
        }
    }

    func snoozeAlarm() {
        guard let alarm = ringing?.alarm else { return }
        snooze(alarm)
    }

    private func snooze(_ alarm: Alarm) {
        let root = alarm.origin ?? alarm.id
        if ringing?.alarm.id == alarm.id { dismissAlarm() }
        native.clearDelivered(alarm.id)
        let existing = preferences.alarms.filter { $0.origin == root || ($0.id == alarm.id && !$0.daily) }
        for other in existing { deleteAlarm(other.id) }
        addAlarm(title: alarm.title, at: Date().addingTimeInterval(Double(preferences.snoozeMinutes * 60)), origin: root)
        if !paused {
            enqueue(Feedback(profile: AlertProfile(sound: .off, vibration: .single, strength: 0.4), rhythm: nil, kind: .alarm))
        }
    }

    func dismissAlarm() {
        if let id = ringing?.alarm.id { native.clearDelivered(id) }
        ringing = nil
        nextAlarmPulse = .distantFuture
        firstSnoozeTap = nil
        feedback.removeAll { $0.kind == .alarm }
        motor.cancel()
        refreshCapture()
    }

    func startRecording() {
        motor.cancel()
        tapOffsets = []
        recordStart = nil
        acceptRawTapsAfter = DispatchTime.now().uptimeNanoseconds + 180_000_000
        failedSend = nil
        recording = true
        status = ""
        _ = motor.drainTaps()
        refreshCapture()
    }

    func stopRecording() {
        recording = false
        refreshCapture()
        playFeedback()
    }

    func addTap(at time: UInt64 = DispatchTime.now().uptimeNanoseconds) {
        guard recording else { return }
        let base = recordStart ?? time
        guard time >= base else { return }
        let offset = Int((time - base) / 1_000_000)
        if offset > Rhythm.maximumLength {
            stopRecording()
            return
        }
        if let last = tapOffsets.last, offset - last < Rhythm.minimumGap { return }
        recordStart = base
        tapOffsets.append(offset)
        if tapOffsets.count == Rhythm.maximumTaps { stopRecording() }
    }

    private func refreshCapture() {
        captureGeneration += 1
        let generation = captureGeneration
        let needed = recording || (preferences.tapToSnooze && (ringing?.until ?? .distantPast) > Date())
        if needed && captureTimer == nil {
            let timer = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.receiveTaps() }
            }
            timer.tolerance = 0.005
            RunLoop.main.add(timer, forMode: .common)
            captureTimer = timer
        } else if !needed {
            captureTimer?.invalidate()
            captureTimer = nil
        }
        Task {
            guard generation == captureGeneration else { return }
            _ = await motor.listen(needed)
        }
    }

    private func receiveTaps() {
        let taps = motor.drainTaps()
        if recording {
            for tap in taps where tap >= acceptRawTapsAfter { addTap(at: tap) }
            if let recordStart, DispatchTime.now().uptimeNanoseconds - recordStart > UInt64(Rhythm.maximumLength) * 1_000_000 {
                stopRecording()
            }
            return
        }
        guard preferences.tapToSnooze, let ring = ringing else { return }
        if ring.until < Date() {
            if firstSnoozeTap != 0 {
                firstSnoozeTap = 0
                refreshCapture()
            }
            return
        }
        for tap in taps {
            if let last = firstSnoozeTap, tap > last,
               (85_000_000...460_000_000).contains(tap - last) {
                snoozeAlarm()
                break
            }
            firstSnoozeTap = tap
        }
    }

    func offer(name: String, relayAddress: String) async throws -> String {
        let url = try PartnerRelay.endpoint(relayAddress)
        try await relay.check(url)
        let invite = RelayInvite(relay: url)
        let code = try invite.code()
        try saveContact(invite, name: name, inviting: true)
        return code
    }

    func join(name: String, code: String) async throws {
        let invite = try RelayInvite.parse(code)
        try await relay.check(invite.relay)
        try saveContact(invite, name: name, inviting: false)
    }

    private func saveContact(_ invite: RelayInvite, name: String, inviting: Bool) throws {
        let label = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(45))
        guard !label.isEmpty else { throw FriendlyError.message("Give this person a name.") }
        if preferences.contacts.contains(where: { $0.id == invite.id }) {
            throw FriendlyError.message("This invite is already in People.")
        }
        guard preferences.contacts.count < 16 else { throw FriendlyError.message("You can keep up to 16 people.") }
        let contact = Contact(id: invite.id, name: label, relay: invite.relay, secret: invite.secret, inviting: inviting)
        preferences.contacts.append(contact)
        guard persist() else {
            preferences.contacts.removeAll { $0.id == contact.id }
            throw FriendlyError.message(status)
        }
        selectedContact = contact.id
        checkPeers()
    }

    func inviteCode(for contact: Contact) -> String? {
        guard contact.inviting else { return nil }
        return try? RelayInvite(relay: contact.relay, id: contact.id, secret: contact.secret).code()
    }

    func forgetContact(_ contact: Contact) {
        preferences.contacts.removeAll { $0.id == contact.id }
        preferences.inbox.removeAll { $0.contactID == contact.id }
        if selectedContact == contact.id { selectedContact = preferences.contacts.first?.id }
        persist()
        if preferences.contacts.isEmpty { relayStatus = "" }
    }

    func sendKnock(to contact: Contact) async {
        guard !isSending, let rhythm = Rhythm(tapOffsets) else { return }
        if recording { stopRecording() }
        let pending: KnockEntry
        if let retry = failedSend, retry.contactID == contact.id, retry.rhythm == rhythm {
            pending = retry
        } else {
            pending = KnockEntry(id: UUID(), contactID: contact.id, rhythm: rhythm, date: Date(), incoming: false)
        }
        isSending = true
        defer { isSending = false }
        do {
            try await relay.send(rhythm, to: contact, id: pending.id, date: pending.date)
            guard preferences.contacts.contains(where: { $0.id == contact.id }) else { return }
            appendKnock(pending)
            persist()
            failedSend = nil
            tapOffsets = []
            status = "Knock sent to \(contact.name)."
        } catch {
            failedSend = pending
            status = error.localizedDescription
        }
    }

    private func checkPeers() {
        guard !checkingPeers, !preferences.contacts.isEmpty else { return }
        checkingPeers = true
        let contacts = preferences.contacts
        Task {
            defer { checkingPeers = false }
            var failures = 0
            await withTaskGroup(of: (Contact, [SealedKnock]?).self) { group in
                for contact in contacts {
                    group.addTask { [relay] in (contact, try? await relay.receive(for: contact)) }
                }
                for await (contact, envelopes) in group {
                    guard preferences.contacts.contains(where: { $0.id == contact.id }) else { continue }
                    guard let envelopes else { failures += 1; continue }
                    for envelope in envelopes {
                        let safeToAcknowledge = receive(envelope, from: contact)
                        if safeToAcknowledge { try? await relay.acknowledge(envelope, from: contact) }
                    }
                }
            }
            if !preferences.contacts.isEmpty {
                let nextStatus = switch failures {
                case 0: "Relay connected"
                case contacts.count: "Relay unreachable · retrying"
                default: "Some relays unreachable · retrying"
                }
                if nextStatus != relayStatus { relayStatus = nextStatus }
            }
        }
    }

    private func receive(_ envelope: SealedKnock, from contact: Contact) -> Bool {
        if preferences.seenKnocks[envelope.id] != nil { return true }
        guard let entry = relay.open(envelope, from: contact) else { return true }
        let previous = preferences
        preferences.seenKnocks = preferences.seenKnocks.filter { $0.value > Date().addingTimeInterval(-8 * 86_400) }
        preferences.seenKnocks[entry.id] = Date()
        appendKnock(entry)
        guard persist() else {
            preferences = previous
            return false
        }
        addActivity(.peer, contact.name)
        enqueue(Feedback(profile: profile(.peer), rhythm: entry.rhythm, kind: .peer))
        return true
    }

    private func appendKnock(_ entry: KnockEntry) {
        preferences.inbox.append(entry)
        preferences.inbox.sort { $0.date > $1.date }
        preferences.inbox = Array(preferences.inbox.prefix(150))
    }
}
